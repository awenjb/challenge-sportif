// SQL stores activity quantities as decimal NUMERICs. Adding their JSON
// numbers in binary can put an exact quota crossing just below the threshold.
// Keep the integer mantissa and base-10 scale until the sum is requested.
const powers = [1n]
const power10 = (n) => {
  while (powers.length <= n) powers.push(powers[powers.length - 1] * 10n)
  return powers[n]
}

export class DecimalSum {
  #mantissa = 0n
  #scale = 0

  add(value) {
    const n = Number(value)
    if (!Number.isFinite(n)) throw new RangeError('Quantité invalide')
    if (Number.isSafeInteger(n)) return this.#combine(BigInt(n), 0)
    const match = String(n).match(/^(-?)(\d+)(?:\.(\d+))?(?:e([+-]?\d+))?$/i)
    if (!match) throw new RangeError('Quantité invalide')
    const [, sign, whole, decimals = '', exponent = '0'] = match
    let scale = decimals.length - Number(exponent)
    let mantissa = BigInt(sign + whole + decimals)
    if (scale < 0) {
      mantissa *= power10(-scale)
      scale = 0
    }
    return this.#combine(mantissa, scale)
  }

  #combine(mantissa, scale) {
    const common = Math.max(this.#scale, scale)
    this.#mantissa =
      this.#mantissa * power10(common - this.#scale) + mantissa * power10(common - scale)
    this.#scale = common
    return this
  }

  merge(other) {
    return this.#combine(other.#mantissa, other.#scale)
  }

  get value() {
    return Number(this.#mantissa.toString() + 'e-' + this.#scale)
  }
}
