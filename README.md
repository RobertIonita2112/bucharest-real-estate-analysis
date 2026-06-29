# Bucharest Real Estate Market Analysis

An end-to-end data analytics project exploring the Bucharest residential property market across three segments: sale listings, sale offers, and rentals. Built with **Power BI**, with a parallel **SQL** implementation of the cleaning pipeline included for reproducibility.

> **Central question:** *What drives property prices in Bucharest, and where is the best value for investors?*

---

## TL;DR — Key Findings

1. **The North dominates the premium segment.** Primăverii, Aviatorilor, Soseaua Nordului, and Kiseleff lead the city with **€3,000–4,000/sqm**. The cheapest zones (Prelungirea Ghencea, Theodor Pallady, Berceni) sit around **€900/sqm** — roughly a **4x price gap** across the city.

2. **Proximity to the subway is a clear price driver.** Price/sqm declines visibly with distance to metro; top-priced properties are almost exclusively within 1km of a station. **~67% of all listings are within 1km of a metro stop** — metro coverage is high in Bucharest.

3. **Apartment size matters less per sqm than expected.** Price/sqm rises only moderately with room count (€1,250 → €1,650 from studio to 4-room). The big jump is in **total price** (€47K studio → €170K four-room), but that difference is mostly driven by surface, not a per-sqm premium.

4. **Construction year is a confounded driver.** Post-2010 buildings *appear* cheaper per sqm — but this is because the post-2010 construction boom happened in **affordable peripheral zones** (Theodor Pallady, Berceni, Militari), not because newer construction is intrinsically cheaper. **Zone explains the apparent age effect.**

5. **Best investment value: Theodor Pallady.** Lowest price/sqm in the city (€900) with good metro access (~700m walk) **AND** highest rental yield (**9.06% annual gross**, ~11 years payback). Premium northern zones return only 3.7–5.2% yield — a counterintuitive but consistent finding: the most expensive zones are the worst investments by yield.

---

## Dataset

Source: public Bucharest housing data scraped from `imobiliare.ro`, published on Kaggle.

| Table | Rows (after cleaning) | Description |
|-------|----------------------|-------------|
| `house_sales_april_2021` | ~9,065 | Sale listings from April 2021 (asking prices) |
| `house_rentals` | ~8,800 | Rental listings, September 2020 (monthly rent in EUR) |
| `house_offers` | ~7,400 | Active sale listings (modeled and connected; reserved for future analysis) |

All three tables contain **asking prices from listings**, not finalized transactions. The dataset is best understood as a snapshot of supply-side market data.

**Key modeling note:** the `id` column is **not a shared key** across tables — it is per-file row numbering, so the tables cannot be joined on it. The real link between them is the **neighborhood (`location_area`)**, enabling cross-segment analyses.

---

## Data Cleaning (Power Query)

All cleaning is reproducible — implemented in Power Query so it re-applies on data refresh. A parallel **SQL implementation** (`cleaning.sql`) is included to demonstrate the same logic in declarative SQL using views.

Key cleaning decisions:

- **Invalid prices removed:** `price > 0` (the sales table contained records with €0 prices, clearly data errors).
- **Surface filtering:** kept only `built_surface > 15` to remove the long tail of 1m² data-entry errors that distorted price-per-sqm calculations.
- **Price-per-sqm sanity range:** kept properties between €500 and €5,000/sqm. This removed both data-entry errors (€110/sqm) and clear outliers (€870,000/sqm caused by surface=1m² typos).
- **Subway distance:** filtered `subway_dist < 5,000m` — Bucharest is ~20km wide, so values up to 320,000m were geocoding errors.
- **Amenity nulls → 0:** for `garages_count`, `parking_lots_count`, `balconies_count`, `kitchens_count`, `bathrooms_count`, null means "the property doesn't have one." Replaced with 0, not treated as missing data.
- **`level` kept as text:** floors contain non-numeric values ("Parter", "Demisol", "Mansardă", "P+3E"). Forcing numeric type produced errors. Floor is a category, not a quantity.
- **Date parsing:** `updated_at` was in `dd.mm.yyyy` Romanian format. Resolved with locale-aware type conversion (Romanian).
- **Readable categories:** `furnished` and `heater_owner` recoded from 0/1 to descriptive labels.
- **Whitespace cleanup** on `location_area` (Trim + Clean) to prevent duplicate-looking neighborhoods.
- **Source tag:** a `market_type` column ("Offer" / "Sale" / "Rental") identifies each row's origin for cross-segment work.

**Distinction worth highlighting:** null was treated as **absence** (amenity counts → 0) in some columns but as **genuinely missing** (e.g. `max_level`, `construction_year`) in others, where it was left as null rather than invented. This judgment is part of being honest with data.

---

## Data Model (Star Schema)

A dedicated dimension table `Dim_zone` (unique neighborhoods, column `Areas`) was built by referencing one fact table, keeping only the location column, appending the others, and removing duplicates.

```
                  Dim_zone (Areas)
                /        |         \
            1:*         1:*         1:*
              /          |           \
   house_offers   house_sales   house_rentals
```

- All three fact tables relate to `Dim_zone` as **many-to-one**, single-direction filtering.
- A single neighborhood slicer therefore filters all three tables simultaneously, enabling apples-to-apples comparisons across sales and rentals on the same zone — including the critical yield calculation that combines both.

Additional model helpers in `Dim_zone`:
- `Sales Count In Zone` — calculated column with the number of sale listings per zone, used to enforce a volume floor on zone-level aggregates.
- `Rentals Count In Zone` — same idea for rentals; used as a volume filter on yield calculations.

---

## Key DAX Measures

Core measures (~15 total). Highlights:

| Measure | Purpose |
|---------|---------|
| `Sales Count`, `Rentals Count`, `Offers Count` | Row counts per segment |
| `Avg Sale Price per sqm` | Weighted price/sqm via `DIVIDE(SUM(price), SUM(built_surface))` — `DIVIDE` guards against divide-by-zero |
| `Median Sale Price` | Median chosen over mean for headline figures — robust to luxury outliers |
| `Avg Rental Price per sqm` | Monthly rent normalized by surface |
| `Rental Yield %` | `(Avg Rental Price per sqm × 12) / Avg Sale Price per sqm × 100` — annualized gross yield |
| `Years to Recoup` | `100 / Rental Yield %` — payback period in years from rental income |
| `% Near Metro` | Share of properties within 1km of a metro station |
| `Best Zone Yield` | Max yield across zones with sufficient volume (uses `MAXX` + filtered iteration) |
| `Fastest Payback` | Min years to recoup, mirror of above |

Calculated columns include:
- `price_per_sqm` (in each fact table, used for outlier filtering)
- `Construction Era` (Before 1977 / 1977-1990 / 1990-2010 / After 2010 / Unknown) with paired `Era Order` for chronological sort

**Methodological choices worth noting:**

- **Median alongside mean** for prices. At the city scale, the mean is pulled upward by luxury outliers; the median (~€85K) reflects the typical property. The mean-median gap itself signals zone polarization.
- **`SUM(price) / SUM(surface)` rather than `AVERAGE(price/surface)`** for price-per-sqm. Averaging per-row ratios lets small expensive apartments distort the result; the ratio of totals gives the correctly weighted price/sqm.
- **Volume floor of 15 listings per zone**, applied across all zone-level visuals. Without it, a zone with 2–3 listings could dominate the "best yield" ranking (e.g., Amzei showed 11.2% yield based on a single sale listing — clearly unreliable). The volume filter is also embedded directly inside the `MAXX`/`MINX` iterators for the leaderboard KPIs, not just on the visuals, so card values are honest.

---

## Dashboard

A 3-page interactive Power BI report:

**Page 1 — Market Overview**
![Market Overview](screenshots/Market_Analysis_2021.PNG)
City-level KPIs (total listings, median price, avg €/sqm, avg rental yield), Top 10 most expensive vs. Top 10 most affordable neighborhoods, and an interactive Bucharest map.

**Page 2 — Price Drivers**
![Price Drivers](screenshots/Price_Drivers.PNG)
What moves price: subway-distance scatter (with trend line), price-by-room-count, median total price by room count, and construction era distribution. Includes context KPIs (avg subway distance, avg build year, median surface, % within 1km of metro).

**Page 3 — Investment Analysis**
![Investment Analysis](screenshots/Investment_Analysis.PNG)
The payoff: a table of *underpriced zones* (low price/sqm + close metro), a table of *top rental-yield zones*, KPI cards for best zone yield and fastest payback, and an "Investment Map" scatter showing every zone's position on the price-vs-metro plane.

A shared zone slicer (`Filter by Area`) filters all three pages simultaneously, demonstrating the star-schema model in action.

---

## Methodological Notes & Limitations

Honest disclosure of what the data can and cannot tell us:

- **All three tables are asking prices from listings**, not finalized transaction prices. Conclusions describe supply-side market conditions, not actual sale outcomes. An initial plan of "asking vs. actual price gap" was abandoned once the data source was verified — the dataset doesn't support that question.
- **Geocoding limitations:** Bing Maps occasionally misplaced neighborhoods with ambiguous names (e.g., "Turda" resolved to Turda city in Tulcea County). Affected zones were filtered from the map visualization; all other analyses are unaffected.
- **Sale-surface convention:** all price/sqm calculations use `built_surface` to match Romanian market reporting standards. Using `useful_surface` instead produces nearly identical yield figures (7.0% vs 7.1% at the city level), so conclusions are stable to this choice.
- **Volume thresholds:** zone-level averages computed on fewer than 15 listings are excluded. This is enforced both at the visual level and inside aggregation measures (`MAXX(FILTER(Dim_zone, ...))`), so leaderboard cards don't get inflated by tiny-sample zones.
- **Yield is available only for zones with sufficient listings in both sales and rentals.** Some neighborhoods (e.g., Doamna Ghica with 14 rentals) fall just below the volume threshold and don't appear in yield comparisons — a deliberate trade-off for credibility over coverage.
- **Construction era is confounded with zone.** Data shows post-2010 buildings as cheaper per sqm, but this is because the construction boom happened in affordable peripheral zones, not because newer construction is intrinsically cheaper. A clear case of **correlation explained by a third variable** — noted explicitly so the headline doesn't mislead.

---

## Tools & Skills Demonstrated

- **Power BI** — data modeling (star schema with three fact tables), DAX measures and calculated columns, custom JSON theme, multi-page interactive dashboard design
- **Power Query (M)** — multi-step cleaning pipelines, error debugging across type conversions, append operations for dimension construction, locale-aware date conversions
- **DAX** — aggregations (SUM, MEDIAN, AVERAGE), iterators (MAXX, MINX, AVERAGEX) with embedded `FILTER`, `DIVIDE` for safe division, calculated columns with `SWITCH(TRUE())`, sort-by-column pairing for categorical ordering
- **SQL** — parallel implementation of the cleaning pipeline using views (`cleaning.sql`); `CASE WHEN` for categorical recoding, `COALESCE` for null handling, `UNION` for dimension construction
- **Analytical thinking** — choosing median over mean for skewed distributions, weighted vs simple averages, identifying confounding variables, distinguishing absent vs missing data, setting volume floors for statistical credibility, recognizing when the data doesn't support a question and reframing it

