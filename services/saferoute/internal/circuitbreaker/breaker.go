// Package circuitbreaker protects SafeRoute calls to the Sustainability service
// and serves cached or static guidance when Sustainability is unhealthy (AB#936).
//
// The breaker moves through three states:
//
//	closed    -> calls pass through; consecutive failures open the breaker.
//	open      -> calls fail fast with ErrOpen until the open timeout elapses.
//	half-open -> a limited number of trial calls pass; enough successes close
//	             the breaker, any failure opens it again.
//
// Standard library only: no Redis client is imported, so tests run offline.
package circuitbreaker

import (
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
}

// Breaker is a concurrency-safe circuit breaker.
type Breaker struct {
	mu               sync.Mutex
	failureThreshold int
	successThreshold int
	halfOpenMaxCalls int
	openTimeout      time.Duration
	now              func() time.Time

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
		state:            StateClosed,
	}
}

func (b *Breaker) transition(to State) {
	if b.state == to {
		return
	}
	b.transitions = append(b.transitions, Transition{From: b.state, To: to, At: b.now()})
	b.state = to
	b.generation++
	b.failures, b.successes, b.halfOpenUsed = 0, 0, 0
	if to == StateOpen {
		b.openedAt = b.now()
	}
}

// allow decides whether a call may proceed and returns the generation it belongs to.
func (b *Breaker) allow() (uint64, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.state == StateOpen && b.now().Sub(b.openedAt) >= b.openTimeout {
		b.transition(StateHalfOpen)
	}
	switch b.state {
	case StateOpen:
		return 0, ErrOpen
	case StateHalfOpen:
		if b.halfOpenUsed >= b.halfOpenMaxCalls {
			return 0, ErrOpen
		}
		b.halfOpenUsed++
	}
	return b.generation, nil
}

func (b *Breaker) record(gen uint64, success bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if gen != b.generation {
		return // stale result from before the last transition
	}
	switch b.state {
	case StateClosed:
		if success {
			b.failures = 0
			return
		}
		b.failures++
		if b.failures >= b.failureThreshold {
			b.transition(StateOpen)
		}
	case StateHalfOpen:
		if !success {
			b.transition(StateOpen)
			return
		}
		b.successes++
		if b.successes >= b.successThreshold {
			b.transition(StateClosed)
		}
	}
}

// State returns the current state, moving from open to half-open when the timeout has elapsed.
func (b *Breaker) State() State {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.state == StateOpen && b.now().Sub(b.openedAt) >= b.openTimeout {
		b.transition(StateHalfOpen)
	}
	return b.state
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
	gen, err := b.allow()
	if err != nil {
		return err
	}
	err = fn()
	b.record(gen, err == nil)
	return err
}
