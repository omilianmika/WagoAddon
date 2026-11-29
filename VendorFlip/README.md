# VendorFlip (Classic Era)

Scans the AH for buyouts **below vendor sell price**, buys them, auto-vendors them.

## Install – WeakAura (import string)
1. Copy everything in `VendorFlip.wa.txt`.
2. `/wa` → **Import** → paste → **Import**.
3. `/reload`.

(Manual alternative: New → Text, Actions → On Init → Custom → paste `init.lua`.)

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

## Settings
In the panel (saved between sessions):
- **Min profit (s)** – minimum profit per deal in silver (default 10).
- **Min ROI %** – minimum return on investment (default 0).
Press Enter to apply; the list updates instantly without a new scan.

Top of `init.lua`: `MAX_ROWS`, `MAX_PAGES`.

## Dev
Edit `init.lua`, then run `./build.sh` to regenerate the addon and `VendorFlip.wa.txt`.
