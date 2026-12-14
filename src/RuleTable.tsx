import type { Rule } from './app-model'
import { fmt } from './app-model'
import { orderSports } from './sports-order.mjs'
import { SportIcon } from './ui'

// Tableau de barèmes commun à la prévisualisation et à l’édition active.
export default function RuleTable({ rules }: { rules: Rule[] }) {
  return (
    <div className="scroll">
      <table>
        <thead>
          <tr>
            <th>Activité</th>
            <th>1 point /</th>
            <th>Quota hebdomadaire</th>
            <th>Au-delà</th>
          </tr>
        </thead>
        <tbody>
          {orderSports(rules).map((r) => (
            <tr key={r.id}>
              <td>
                <span className="sport-name">
                  <SportIcon label={r.label} />
                  {r.label}
                </span>
              </td>
              <td>
                {fmt(r.units_per_point)} {r.unit}
              </td>
              <td>
                {r.full_rate_limit === null ? 'Non défini' : fmt(r.full_rate_limit) + ' ' + r.unit}
              </td>
              <td>{r.full_rate_limit === null ? '-' : fmt(r.excess_rate * 100) + ' %'}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}
