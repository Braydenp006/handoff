# bills

Money is never a float. Amounts come in as strings or `decimal.Decimal` and are
kept as integers of the currency's minor unit (cents, fils, yen).

## currency.py

`MINOR_UNITS` gives the decimal places per currency: USD 2, EUR 2, CAD 2,
JPY 0, CLP 0, KWD 3, BHD 3. Any other code is a `ValueError`.

`to_minor(amount, code)` turns `"12.34"` into `1234` for USD. Trailing zeros do
not count (`"100.00"` is fine for JPY), but a non-zero digit past the
currency's places is a `ValueError` (`"1.5"` in JPY, `"0.001"` in USD). Negative
amounts are allowed. `from_minor(n, code)` is the inverse and returns a Decimal
with exactly the currency's places (`Decimal("12.30")`, `Decimal("5")` for JPY).

## allocate.py

`allocate(total, weights)` splits an integer `total` into `len(weights)`
integers that sum to exactly `total`. Weights are non-negative integers or
Decimals with at least one above zero, otherwise `ValueError`.

Largest remainder: each part first gets `floor(|total| * w / sum(w))`; the
units still missing go one each to the parts with the largest fractional
remainders, ties to the lower index. A negative total is split as its absolute
value and every part negated. A zero weight always gets 0.

## invoice.py

`build(lines, currency, discount_percent="0", tax_percent="0", payers=(1,))`

- `lines` is a list of `(description, quantity, unit_price)`; quantity is an
  int of at least 1, unit_price a string or Decimal in the currency (it may
  have more places than the currency, e.g. `"0.125"` per unit).
- Each line's net is `quantity * unit_price * (1 - discount_percent / 100)`,
  rounded to the currency's minor unit **half to even**, once per line.
- `subtotal` is the sum of the line nets. `tax` is `subtotal * tax_percent / 100`
  rounded half to even, once, on the subtotal (never per line).
- `total = subtotal + tax`, and `shares = allocate(total, payers)`.

It returns a dict of minor-unit integers: `{"lines": [...], "subtotal": ...,
"tax": ..., "total": ..., "shares": [...]}`. Percentages are strings or
Decimals from 0 to 100, otherwise `ValueError`.
