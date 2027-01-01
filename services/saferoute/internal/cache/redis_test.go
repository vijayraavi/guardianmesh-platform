package cache

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"net"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/vijayraavi/guardianmesh-platform/services/saferoute/internal/circuitbreaker"
)

// fakeRESPServer is an in-process minimal RESP2 server supporting GET and SET for offline tests.
type fakeRESPServer struct {
	ln    net.Listener
	mu    sync.Mutex
	store map[string]string
}

func startFakeRESP(t *testing.T) *fakeRESPServer {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	s := &fakeRESPServer{ln: ln, store: map[string]string{}}
	go func() {
		for {
			conn, err := ln.Accept()
			if err != nil {
				return
			}
			go s.handle(conn)
		}
	}()
	t.Cleanup(func() { _ = ln.Close() })
	return s
}

func (s *fakeRESPServer) handle(conn net.Conn) {
	defer conn.Close()
	r := bufio.NewReader(conn)
	w := bufio.NewWriter(conn)
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return
		}
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "*") {
			return
		}
		n, err := strconv.Atoi(line[1:])
		if err != nil {
			return
		}
		args := make([]string, 0, n)
		for i := 0; i < n; i++ {
			lenLine, err := r.ReadString('\n')
			if err != nil {
				return
			}
			blen, err := strconv.Atoi(strings.TrimPrefix(strings.TrimSpace(lenLine), "$"))
			if err != nil {
				return
			}
			buf := make([]byte, blen+2)
			if _, err := r.Read(buf); err != nil {
				return
			}
			args = append(args, string(buf[:blen]))
		}
		cmd := strings.ToUpper(args[0])
		switch cmd {
		case "SET":
			s.mu.Lock()
			s.store[args[1]] = args[2]
			s.mu.Unlock()
			_, _ = w.WriteString("+OK\r\n")
		case "GET":
			s.mu.Lock()
			v, ok := s.store[args[1]]
			s.mu.Unlock()
			if !ok {
				_, _ = w.WriteString("$-1\r\n")
			} else {
				_, _ = fmt.Fprintf(w, "$%d\r\n%s\r\n", len(v), v)
			}
		default:
			_, _ = w.WriteString("-ERR unsupported\r\n")
		}
		_ = w.Flush()
	}
}

func TestRESPClientAndTieredFallback(t *testing.T) {
	srv := startFakeRESP(t)
	rc, err := NewRESPClient("redis://"+srv.ln.Addr().String(), 500*time.Millisecond)
	if err != nil {
		t.Fatalf("NewRESPClient: %v", err)
	}

	ctx := context.Background()
	if _, err := rc.Get(ctx, "missing"); !errors.Is(err, circuitbreaker.ErrCacheMiss) {
		t.Fatalf("expected ErrCacheMiss, got %v", err)
	}

	mem := circuitbreaker.NewMemoryCache(nil)
	tiered := circuitbreaker.NewTieredCache(circuitbreaker.NewRedisCache(rc, "saferoute:aq:"), mem)

	if err := tiered.Set(ctx, "riverside", `{"index":62}`, 30*time.Second); err != nil {
		t.Fatalf("tiered.Set: %v", err)
	}
	v, err := tiered.Get(ctx, "riverside")
	if err != nil || v != `{"index":62}` {
		t.Fatalf("tiered.Get = %q, %v", v, err)
	}

	// Simulate Redis outage: TieredCache must still serve from the in-memory secondary.
	_ = srv.ln.Close()
	v, err = tiered.Get(ctx, "riverside")
	if err != nil || v != `{"index":62}` {
		t.Fatalf("fallback Get during Redis outage = %q, %v", v, err)
	}
}

func TestRESPClientInvalidURL(t *testing.T) {
	for _, bad := range []string{"http://localhost:6379", "redis://", "redis://localhost:6379/notanumber"} {
		if _, err := NewRESPClient(bad, time.Second); err == nil {
			t.Fatalf("expected error for %q", bad)
		}
	}
}
