// Package circuitbreaker protects SafeRoute calls to the Sustainability service
// and serves cached or static guidance when Sustainability is unhealthy (AB#936, AB#962).
//
// The breaker moves through three states:
//
//	closed    -> calls pass through; consecutive failures open the breaker.
//	open      -> calls fail fast with ErrOpen until the open timeout elapses.
//	half-open -> a limited number of trial calls pass; enough successes close
//	             the breaker, any failure opens it again.
//
// Standard library only: no third-party client is imported, so tests run offline.
package circuitbreaker

import (
	"context"
	"errors"
	"sync"
	"time"
)

// State is the circuit breaker state.
type State int

const (
	// StateClosed lets calls through.
	StateClosed State = iota
	// StateOpen rejects calls until the open timeout elapses.
	StateOpen
	// StateHalfOpen lets a limited number of trial calls through.
	StateHalfOpen
)

// String returns the lowercase state name, used in logs and degraded responses.
func (s State) String() string {
	switch s {
	case StateClosed:
		return "closed"
	case StateOpen:
		return "open"
	case StateHalfOpen:
		return "half-open"
	default:
		return "unknown"
	}
}

// ErrOpen is returned when the breaker is open, or half-open with no trial slots left.
var ErrOpen = errors.New("circuit breaker is open")

// Settings configures a Breaker. Zero values fall back to defaults.
type Settings struct {
	// FailureThreshold is the number of consecutive failures in closed state that opens the breaker. Default 3.
	FailureThreshold int
	// SuccessThreshold is the number of consecutive successes in half-open state that closes the breaker. Default 2.
	SuccessThreshold int
	// HalfOpenMaxCalls is the number of trial calls allowed while half-open. Default SuccessThreshold.
	HalfOpenMaxCalls int
	// OpenTimeout is how long the breaker stays open before allowing trial calls. Default 30s.
	OpenTimeout time.Duration
	// Now returns the current time. Default time.Now. Tests inject a fake clock.
	Now func() time.Time
	// OnTransition is an optional callback invoked outside the lock whenever the breaker changes state.
	OnTransition func(ctx context.Context, tr Transition)
}

// Stats is a point-in-time observability snapshot of the breaker, suitable for JSON endpoints.
type Stats struct {
	State            string     `json:"state"`
	FailureCount     int        `json:"failureCount"`
	FailureThreshold int        `json:"failureThreshold"`
	SuccessCount     int        `json:"successCount"`
	SuccessThreshold int        `json:"successThreshold"`
	HalfOpenMaxCalls int        `json:"halfOpenMaxCalls"`
	OpenTimeoutMs    int64      `json:"openTimeoutMs"`
	LastTransitionAt *time.Time `json:"lastTransitionAt,omitempty"`
	LastTransition   string     `json:"lastTransition,omitempty"`
	TransitionsTotal int        `json:"transitionsTotal"`
}

// Breaker is a concurrency-safe circuit breaker.
type Breaker struct {
	mu               sync.Mutex
	failureThreshold int
	successThreshold int
	halfOpenMaxCalls int
	openTimeout      time.Duration
	now              func() time.Time
	onTransition     func(ctx context.Context, tr Transition)

	state        State
	failures     int
	successes    int
	halfOpenUsed int
	openedAt     time.Time
	generation   uint64
	transitions  []Transition
}

// Transition records one state change.
type Transition struct {
	From State
	To   State
	At   time.Time
}

// New creates a closed breaker.
func New(s Settings) *Breaker {
	if s.FailureThreshold <= 0 {
		s.FailureThreshold = 3
	}
	if s.SuccessThreshold <= 0 {
		s.SuccessThreshold = 2
	}
	if s.HalfOpenMaxCalls <= 0 {
		s.HalfOpenMaxCalls = s.SuccessThreshold
	}
	if s.OpenTimeout <= 0 {
		s.OpenTimeout = 30 * time.Second
	}
	if s.Now == nil {
		s.Now = time.Now
	}
	return &Breaker{
		failureThreshold: s.FailureThreshold,
		successThreshold: s.SuccessThreshold,
		halfOpenMaxCalls: s.HalfOpenMaxCalls,
		openTimeout:      s.OpenTimeout,
		now:              s.Now,
		onTransition:     s.OnTransition,
		state:            StateClosed,
	}
}

func (b *Breaker) transitionLocked(to State) (Transition, bool) {
	if b.state == to {
		return Transition{}, false
	}
	tr := Transition{From: b.state, To: to, At: b.now()}
	b.transitions = append(b.transitions, tr)
	b.state = to
	b.generation++
	b.failures, b.successes, b.halfOpenUsed = 0, 0, 0
	if to == StateOpen {
		b.openedAt = tr.At
	}
	return tr, true
}

func (b *Breaker) notify(ctx context.Context, tr Transition, changed bool) {
	if changed && b.onTransition != nil {
		if ctx == nil {
			ctx = context.Background()
		}
		b.onTransition(ctx, tr)
	}
}

// allow decides whether a call may proceed and returns the generation it belongs to.
func (b *Breaker) allow(ctx context.Context) (uint64, error) {
	b.mu.Lock()
	var tr Transition
	var changed bool
	if b.state == StateOpen && b.now().Sub(b.openedAt) >= b.openTimeout {
		tr, changed = b.transitionLocked(StateHalfOpen)
	}
	var gen uint64
	var err error
	switch b.state {
	case StateOpen:
		err = ErrOpen
	case StateHalfOpen:
		if b.halfOpenUsed >= b.halfOpenMaxCalls {
			err = ErrOpen
		} else {
			b.halfOpenUsed++
			gen = b.generation
		}
	default:
		gen = b.generation
	}
	b.mu.Unlock()

	b.notify(ctx, tr, changed)
	return gen, err
}

func (b *Breaker) record(ctx context.Context, gen uint64, success bool) {
	b.mu.Lock()
	var tr Transition
	var changed bool
	if gen == b.generation {
		switch b.state {
		case StateClosed:
			if success {
				b.failures = 0
			} else {
				b.failures++
				if b.failures >= b.failureThreshold {
					tr, changed = b.transitionLocked(StateOpen)
				}
			}
		case StateHalfOpen:
			if !success {
				tr, changed = b.transitionLocked(StateOpen)
			} else {
				b.successes++
				if b.successes >= b.successThreshold {
					tr, changed = b.transitionLocked(StateClosed)
				}
			}
		}
	}
	b.mu.Unlock()

	b.notify(ctx, tr, changed)
}

// State returns the current state, moving from open to half-open when the timeout has elapsed.
func (b *Breaker) State() State {
	b.mu.Lock()
	var tr Transition
	var changed bool
	if b.state == StateOpen && b.now().Sub(b.openedAt) >= b.openTimeout {
		tr, changed = b.transitionLocked(StateHalfOpen)
	}
	st := b.state
	b.mu.Unlock()

	b.notify(context.Background(), tr, changed)
	return st
}

// Snapshot returns an observability summary of the breaker state and counters.
func (b *Breaker) Snapshot() Stats {
	b.mu.Lock()
	var tr Transition
	var changed bool
	if b.state == StateOpen && b.now().Sub(b.openedAt) >= b.openTimeout {
		tr, changed = b.transitionLocked(StateHalfOpen)
	}
	stats := Stats{
		State:            b.state.String(),
		FailureCount:     b.failures,
		FailureThreshold: b.failureThreshold,
		SuccessCount:     b.successes,
		SuccessThreshold: b.successThreshold,
		HalfOpenMaxCalls: b.halfOpenMaxCalls,
		OpenTimeoutMs:    b.openTimeout.Milliseconds(),
		TransitionsTotal: len(b.transitions),
	}
	if n := len(b.transitions); n > 0 {
		last := b.transitions[n-1]
		at := last.At.UTC()
		stats.LastTransitionAt = &at
		stats.LastTransition = last.From.String() + "->" + last.To.String()
	}
	b.mu.Unlock()

	b.notify(context.Background(), tr, changed)
	return stats
}

// Transitions returns a copy of the recorded state changes.
func (b *Breaker) Transitions() []Transition {
	b.mu.Lock()
	defer b.mu.Unlock()
	out := make([]Transition, len(b.transitions))
	copy(out, b.transitions)
	return out
}

// Do runs fn when the breaker allows it and records the outcome.
// When the breaker rejects the call, fn is not run and ErrOpen is returned.
func (b *Breaker) Do(fn func() error) error {
	return b.DoContext(context.Background(), func(context.Context) error { return fn() })
}

// DoContext runs fn with ctx when the breaker allows it and records the outcome,
// passing ctx to any OnTransition callback triggered by this call.
func (b *Breaker) DoContext(ctx context.Context, fn func(context.Context) error) error {
	gen, err := b.allow(ctx)
	if err != nil {
		return err
	}
	err = fn(ctx)
	b.record(ctx, gen, err == nil)
	return err
}
