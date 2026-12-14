import { Glyph } from './ui'

export type BonusKind = 'qr' | 'automatic' | 'group'

type FeatureToggleProps = {
  checked: boolean
  disabled: boolean
  onChange: (checked: boolean) => void
}

export function FeatureToggle({ checked, disabled, onChange }: FeatureToggleProps) {
  return (
    <label className="check-label bonus-feature-toggle">
      <input
        type="checkbox"
        checked={checked}
        disabled={disabled}
        onChange={(event) => onChange(event.target.checked)}
      />
      <Glyph name="star" size={16} />
      <span>Mettre en avant sur l’accueil</span>
    </label>
  )
}
