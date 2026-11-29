# VendorFlip (Classic Era)

Scans the AH for buyouts **below vendor sell price**, buys them, auto-vendors them.

## Install – WeakAura
1. WeakAuras → New → **Text** (any). Load: *Always*.
2. Actions → **On Init** → Custom → paste `init.lua`.
3. `/reload`.

## Install – standalone addon (backup if WeakAuras blocks buying)
Copy `addon/VendorFlip` to `Interface\AddOns\VendorFlip`.
If it shows as "out of date", tick *Load out of date AddOns* (or change `## Interface` in the .toc).
Use **either** the WeakAura **or** the addon, not both.

## Use
1. Open AH → panel appears to the right.
2. **Scan** – full getAll scan (every 15 min), otherwise page by page.
3. **Find next** → **BUY** – one click per item (Blizzard requires a click per purchase).
4. **Skip** – drop a deal. **Sort** – toggle Profit / ROI.
5. Each row: price, profit, ROI %. Bottom: **Potential** = total profit, total cost, ROI if you buy everything.
6. Open any vendor → bought items are sold automatically (only the amount you bought).

## Settings (top of `init.lua`)
- `MIN_PROFIT` – minimum profit in copper (default 100 = 1s)
- `MAX_ROWS`, `MAX_PAGES`

## Dev
Edit `init.lua`, then run `./build.sh` to regenerate the addon.
