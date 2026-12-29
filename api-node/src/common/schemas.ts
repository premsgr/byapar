export const date = { type: 'string', format: 'date' }
// No multipleOf 0.01: float rounding makes it reject amounts like 0.29. Postgres rounds to paisa.
export const money = { type: 'number', minimum: 0.01, maximum: 99_999_999 }
export const id = { type: 'integer', minimum: 1, maximum: 2_147_483_647 }
export const uuid = { type: 'string', format: 'uuid' }

/** Nine digits, or empty when not known. */
export const pan = { type: 'string', pattern: '^([0-9]{9})?$' }

/** The phone someone signs in with. */
export const loginPhone = { type: 'string', pattern: '^[0-9]{10}$' }

/** A new PIN. */
export const newPin = { type: 'string', pattern: '^[0-9]{6}$' }

export const object = (required: string[], properties: object) => ({
  type: 'object',
  additionalProperties: false,
  required,
  properties,
})
export const range = object(['from', 'to'], { from: date, to: date })
/** A number in a path, which arrives as text. */
export const idText = { type: 'string', pattern: '^[1-9][0-9]{0,8}$' }
export const idParam = object(['id'], { id: idText })

export type Range = { from: string; to: string }
