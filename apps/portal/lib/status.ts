// Offline mock data for the citizen portal skeleton (AB#926).
// Illustrative sample values only. Live data from the Sustainability and
// SafeRoute services is wired in later stories.

export type Band = "Good" | "Satisfactory" | "Moderate";
export type HeatRisk = "low" | "moderate" | "high";

export interface NeighborhoodStatus {
  id: string;
  name: string;
  airQualityIndex: number;
  band: Band;
  heatRisk: HeatRisk;
  greenAction: string;
}

export interface ServiceStatus {
  name: string;
  language: string;
  healthPath: string;
  state: "planned" | "skeleton";
}

export const neighborhoods: NeighborhoodStatus[] = [
  {
    id: "riverside",
    name: "Riverside",
    airQualityIndex: 62,
    band: "Satisfactory",
    heatRisk: "moderate",
    greenAction: "Walk or cycle the riverside path before 9 AM.",
  },
  {
    id: "market-square",
    name: "Market Square",
    airQualityIndex: 148,
    band: "Moderate",
    heatRisk: "high",
    greenAction: "Use the shaded lane behind the square at peak traffic hours.",
  },
  {
    id: "green-park",
    name: "Green Park",
    airQualityIndex: 41,
    band: "Good",
    heatRisk: "low",
    greenAction: "Join the weekend tree-care walk in Green Park.",
  },
];

export const services: ServiceStatus[] = [
  { name: "Sustainability", language: "Python / FastAPI", healthPath: "/healthz", state: "skeleton" },
  { name: "SafeRoute", language: "Go", healthPath: "/healthz", state: "skeleton" },
];

export function bandFor(aqi: number): Band {
  if (aqi <= 50) return "Good";
  if (aqi <= 100) return "Satisfactory";
  return "Moderate";
}

export function averageAqi(items: NeighborhoodStatus[]): number {
  if (items.length === 0) return 0;
  const total = items.reduce((sum, n) => sum + n.airQualityIndex, 0);
  return Math.round(total / items.length);
}
