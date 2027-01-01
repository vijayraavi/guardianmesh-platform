// Package cache provides a zero-dependency RESP2 Redis client that implements
// circuitbreaker.RedisClient so SafeRoute can use Redis when REDIS_URL is set
// and fall back automatically to in-memory caching when Redis is absent or down.
package cache

import (
	"bufio"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"io"
	"net"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/circuitbreaker"
)

// RESPClient is a minimal, standard-library-only Redis client supporting GET and SET EX
// over plain TCP (redis://) or TLS (rediss://).
type RESPClient struct {
	addr     string
	username string
	password string
	db       int
	useTLS   bool
	timeout  time.Duration
}

// NewRESPClient parses a Redis URL (e.g. redis://127.0.0.1:6379/0 or rediss://host:6380).
func NewRESPClient(rawURL string, timeout time.Duration) (*RESPClient, error) {
	u, err := url.Parse(strings.TrimSpace(rawURL))
	if err != nil {
		return nil, fmt.Errorf("invalid REDIS_URL: %w", err)
	}
	if u.Scheme != "redis" && u.Scheme != "rediss" {
		return nil, fmt.Errorf("unsupported REDIS_URL scheme %q (expected redis or rediss)", u.Scheme)
	}
	host := u.Host
	if host == "" {
		return nil, errors.New("REDIS_URL missing host")
	}
	if _, _, err := net.SplitHostPort(host); err != nil {
		if u.Scheme == "rediss" {
			host = net.JoinHostPort(host, "6380")
		} else {
			host = net.JoinHostPort(host, "6379")
		}
	}
	db := 0
	if p := strings.TrimPrefix(u.Path, "/"); p != "" {
		n, err := strconv.Atoi(p)
		if err != nil || n < 0 {
			return nil, fmt.Errorf("invalid REDIS_URL db %q", p)
		}
		db = n
	}
	if timeout <= 0 {
		timeout = 500 * time.Millisecond
	}
	var user, pass string
	if u.User != nil {
		user = u.User.Username()
		pass, _ = u.User.Password()
	}
	return &RESPClient{
		addr:     host,
		username: user,
		password: pass,
		db:       db,
		useTLS:   u.Scheme == "rediss",
		timeout:  timeout,
	}, nil
}

func (c *RESPClient) dial(ctx context.Context) (net.Conn, error) {
	d := &net.Dialer{Timeout: c.timeout}
	var conn net.Conn
	var err error
	if c.useTLS {
		host, _, _ := net.SplitHostPort(c.addr)
		td := &tls.Dialer{NetDialer: d, Config: &tls.Config{ServerName: host, MinVersion: tls.VersionTLS12}}
		conn, err = td.DialContext(ctx, "tcp", c.addr)
	} else {
		conn, err = d.DialContext(ctx, "tcp", c.addr)
	}
	if err != nil {
		return nil, err
	}
	deadline := time.Now().Add(c.timeout)
	if dl, ok := ctx.Deadline(); ok && dl.Before(deadline) {
		deadline = dl
	}
	_ = conn.SetDeadline(deadline)
	return conn, nil
}

func writeCommand(w *bufio.Writer, args ...string) error {
	if _, err := fmt.Fprintf(w, "*%d\r\n", len(args)); err != nil {
		return err
	}
	for _, a := range args {
		if _, err := fmt.Fprintf(w, "$%d\r\n%s\r\n", len(a), a); err != nil {
			return err
		}
	}
	return w.Flush()
}

func readReply(r *bufio.Reader) (string, bool, error) {
	line, err := r.ReadString('\n')
	if err != nil {
		return "", false, err
	}
	line = strings.TrimSuffix(strings.TrimSuffix(line, "\n"), "\r")
	if len(line) == 0 {
		return "", false, errors.New("empty RESP reply")
	}
	switch line[0] {
	case '+':
		return line[1:], true, nil
	case '-':
		return "", false, errors.New("redis error: " + line[1:])
	case ':':
		return line[1:], true, nil
	case '$':
		n, err := strconv.Atoi(line[1:])
		if err != nil {
			return "", false, err
		}
		if n < 0 {
			return "", false, nil // null bulk string (cache miss)
		}
		buf := make([]byte, n+2)
		if _, err := io.ReadFull(r, buf); err != nil {
			return "", false, err
		}
		return string(buf[:n]), true, nil
	default:
		return "", false, fmt.Errorf("unsupported RESP prefix %q", line[0])
	}
}

func (c *RESPClient) exec(ctx context.Context, args ...string) (string, bool, error) {
	conn, err := c.dial(ctx)
	if err != nil {
		return "", false, err
	}
	defer conn.Close()

	rw := bufio.NewReadWriter(bufio.NewReader(conn), bufio.NewWriter(conn))
	if c.password != "" {
		if c.username != "" {
			if err := writeCommand(rw.Writer, "AUTH", c.username, c.password); err != nil {
				return "", false, err
			}
		} else {
			if err := writeCommand(rw.Writer, "AUTH", c.password); err != nil {
				return "", false, err
			}
		}
		if _, _, err := readReply(rw.Reader); err != nil {
			return "", false, err
		}
	}
	if c.db > 0 {
		if err := writeCommand(rw.Writer, "SELECT", strconv.Itoa(c.db)); err != nil {
			return "", false, err
		}
		if _, _, err := readReply(rw.Reader); err != nil {
			return "", false, err
		}
	}
	if err := writeCommand(rw.Writer, args...); err != nil {
		return "", false, err
	}
	return readReply(rw.Reader)
}

// Get fetches a cached string or returns circuitbreaker.ErrCacheMiss if absent.
func (c *RESPClient) Get(ctx context.Context, key string) (string, error) {
	val, ok, err := c.exec(ctx, "GET", key)
	if err != nil {
		return "", err
	}
	if !ok {
		return "", circuitbreaker.ErrCacheMiss
	}
	return val, nil
}

// Set stores a value with an optional positive TTL (rounded up to whole seconds).
func (c *RESPClient) Set(ctx context.Context, key, value string, ttl time.Duration) error {
	if ttl > 0 {
		secs := int64((ttl + time.Second - 1) / time.Second)
		if secs < 1 {
			secs = 1
		}
		_, _, err := c.exec(ctx, "SET", key, value, "EX", strconv.FormatInt(secs, 10))
		return err
	}
	_, _, err := c.exec(ctx, "SET", key, value)
	return err
}
