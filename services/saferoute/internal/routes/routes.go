// Package routes holds the curated sample route data for the SafeRoute skeleton (AB#925).
// Values are illustrative and for development and tests only.
package routes

import (
	"errors"
	"strings"
)

// Route is one suggested path between two neighborhoods.
type Route struct {
	From            string   `json:"from"`
	To              string   `json:"to"`
	Mode            string   `json:"mode"`
	DistanceKm      float64  `json:"distanceKm"`
	DurationMinutes int      `json:"durationMinutes"`
	AirQualityNote  string   `json:"airQualityNote"`
	Via             []string `json:"via"`
}

// ErrNotFound is returned when no curated route matches the request.
var ErrNotFound = errors.New("no curated route for this pair")

// Dataset names the curated source so responses stay traceable.
const Dataset = "guardianmesh-curated-saferoute-sample"

var sample = []Route{
	{From: "riverside", To: "green-park", Mode: "walk", DistanceKm: 1.8, DurationMinutes: 23,
		AirQualityNote: "Low-traffic riverside path; usually the cleanest-air option.",
		Via:            []string{"riverside path", "park gate"}},
	{From: "market-square", To: "green-park", Mode: "cycle", DistanceKm: 2.6, DurationMinutes: 12,
		AirQualityNote: "Uses the shaded lane behind the square to avoid peak traffic.",
		Via:            []string{"shaded lane", "community hall", "park gate"}},
	{From: "riverside", To: "market-square", Mode: "walk", DistanceKm: 2.1, DurationMinutes: 27,
		AirQualityNote: "Crosses one busy junction; prefer mornings.",
		Via:            []string{"riverside path", "library crossing"}},
}

func norm(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// Find returns the curated route from -> to, matching either direction.
func Find(from, to string) (Route, error) {
	f, t := norm(from), norm(to)
	for _, r := range sample {
		if (r.From == f && r.To == t) || (r.From == t && r.To == f) {
			if r.From == t { // reverse the stored direction
				r.From, r.To = r.To, r.From
				via := make([]string, len(r.Via))
				for i := range r.Via {
					via[i] = r.Via[len(r.Via)-1-i]
				}
				r.Via = via
			}
			return r, nil
		}
	}
	return Route{}, ErrNotFound
}

// Count returns the number of curated routes.
func Count() int { return len(sample) }
