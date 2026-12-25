import { averageAqi, bandFor, neighborhoods, services } from "@/lib/status";

export default function HomePage() {
  const avg = averageAqi(neighborhoods);
  return (
    <main className="page">
      <header className="hero">
        <p className="eyebrow">GuardianMesh</p>
        <h1>Citizen Portal</h1>
        <p className="lede">
          Neighborhood air quality, heat risk and simple green actions. This skeleton shows
          offline sample data; live data from the Sustainability and SafeRoute services comes later.
        </p>
      </header>

      <section aria-labelledby="summary-heading" className="summary">
        <h2 id="summary-heading">Today at a glance</h2>
        <dl className="stats">
          <div>
            <dt>Neighborhoods</dt>
            <dd>{neighborhoods.length}</dd>
          </div>
          <div>
            <dt>Average air quality index</dt>
            <dd>
              {avg} <span className="band">{bandFor(avg)}</span>
            </dd>
          </div>
        </dl>
      </section>

      <section aria-labelledby="neighborhoods-heading">
        <h2 id="neighborhoods-heading">Neighborhoods</h2>
        <ul className="cards">
          {neighborhoods.map((n) => (
            <li key={n.id} className="card">
              <h3>{n.name}</h3>
              <p>
                Air quality index <strong>{n.airQualityIndex}</strong>{" "}
                <span className={`band band-${n.band.toLowerCase()}`}>{n.band}</span>
              </p>
              <p>Heat risk: {n.heatRisk}</p>
              <p className="action">{n.greenAction}</p>
            </li>
          ))}
        </ul>
      </section>

      <section aria-labelledby="services-heading">
        <h2 id="services-heading">Platform services</h2>
        <table>
          <thead>
            <tr>
              <th scope="col">Service</th>
              <th scope="col">Stack</th>
              <th scope="col">Health endpoint</th>
              <th scope="col">Status</th>
            </tr>
          </thead>
          <tbody>
            {services.map((s) => (
              <tr key={s.name}>
                <td>{s.name}</td>
                <td>{s.language}</td>
                <td>
                  <code>{s.healthPath}</code>
                </td>
                <td>{s.state}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </section>

      <footer>
        <p>Sample data for development only. Not live sensor readings.</p>
      </footer>
    </main>
  );
}
