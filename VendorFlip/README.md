# VendorFlip – WeakAura (Classic Era)

Scans the AH for buyouts **below vendor sell price**, buys them, auto-vendors them.

## Install
1. WeakAuras → New → **Text** (any). Load: *Always*.
2. Actions → **On Init** → Custom → paste `init.lua`.
3. `/reload`.

## Use
1. Open AH → panel appears to the right.
2. **Scan** (full getAll scan if available, every 15 min; else page scan).
3. **Find next** → **BUY** (1 click per item – Blizzard requires a click per purchase).
4. **Skip** drops a deal.
5. Bottom line shows **Potential**: total profit, total cost and ROI % if you buy every deal. Each row also shows its ROI %.
6. Open any vendor → bought items sell automatically (only the amount you bought).

## Settings (top of `init.lua`)
- `MIN_PROFIT` – minimum profit in copper (default 100 = 1s)
- `MAX_ROWS`, `MAX_PAGES`

Note: items not cached on the first scan are skipped – scan again to catch them.
