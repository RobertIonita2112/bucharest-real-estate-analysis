-- =====================================================================
-- BUCHAREST REAL ESTATE — Data Cleaning Pipeline (SQL)
-- =====================================================================
-- Replicates in SQL the cleaning steps done in Power Query.
-- Power BI can then consume the resulting views directly,
-- keeping the .pbix file thin and reproducible.
--
-- Dialect:  PostgreSQL (primary).
--           Most syntax also works in SQLite, MySQL, SQL Server.
--           Differences are flagged inline with "-- NOTE:".
--
-- Assumes the three CSV files have been imported as raw tables:
--     house_offers_raw, house_sales_raw, house_rentals_raw
-- =====================================================================


-- =====================================================================
-- STEP 1 — Clean the SALES table
-- =====================================================================
-- A VIEW is a saved query that acts like a virtual table.
-- It does NOT store data — every time it's queried, the SELECT runs
-- and produces fresh results. Clean once in SQL, and Power BI always
-- sees the latest cleaned data automatically.
-- =====================================================================

CREATE OR REPLACE VIEW vw_sales AS
SELECT
    id,
    TRIM(location)        AS location,         -- TRIM removes leading/trailing spaces
    TRIM(location_area)   AS location_area,
    
    price,
    built_surface,
    useful_surface,
    rooms_count,
    construction_year,
    subway_dist,
    
    -- LEVEL kept as text — floors can be "Parter", "Demisol", etc.,
    -- so forcing numeric type would produce errors.
    level,
    max_level,
    
    -- AMENITY counts: null means "doesn't have one", so replace with 0.
    -- COALESCE(col, 0) reads as: "if col is null, use 0 instead".
    COALESCE(garages_count,       0) AS garages_count,
    COALESCE(parking_lots_count,  0) AS parking_lots_count,
    COALESCE(balconies_count,     0) AS balconies_count,
    COALESCE(kitchens_count,      0) AS kitchens_count,
    COALESCE(bathrooms_count,     0) AS bathrooms_count,
    
    -- Recode 0/1 → readable text using CASE WHEN.
    -- CASE WHEN is SQL's if/else: checks conditions in order,
    -- returns the value from the first matching branch.
    CASE
        WHEN furnished = 1 THEN 'Furnished'
        WHEN furnished = 0 THEN 'Unfurnished'
        ELSE 'Unknown'
    END AS furnished,
    
    CASE
        WHEN heater_owner = 1 THEN 'Yes'
        WHEN heater_owner = 0 THEN 'No'
        ELSE 'Unknown'
    END AS heater_owner,
    
    -- COMPUTED COLUMN: price per square meter.
    -- NULLIF guards against divide-by-zero: if built_surface is 0,
    -- NULLIF returns null, and dividing by null yields null (no crash).
    price * 1.0 / NULLIF(built_surface, 0) AS price_per_sqm,
    
    -- CONSTRUCTION ERA: same logic as the DAX SWITCH(TRUE(), ...)
    -- CASE WHEN evaluates top-down; first match wins.
    -- Order matters: most restrictive condition first.
    CASE
        WHEN construction_year IS NULL    THEN 'Unknown'
        WHEN construction_year < 1977     THEN 'Before 1977'
        WHEN construction_year <= 1990    THEN '1977-1990'
        WHEN construction_year <= 2010    THEN '1990-2010'
        ELSE 'After 2010'
    END AS construction_era,
    
    -- ERA ORDER: numeric companion, used to sort chronologically.
    CASE
        WHEN construction_year IS NULL    THEN 5
        WHEN construction_year < 1977     THEN 1
        WHEN construction_year <= 1990    THEN 2
        WHEN construction_year <= 2010    THEN 3
        ELSE 4
    END AS era_order,
    
    'Sale' AS market_type

FROM house_sales_raw

WHERE
    price > 0                                                                -- no zero/negative prices
    AND built_surface  > 15                                                  -- remove 1m² typos
    AND useful_surface > 0
    AND subway_dist    < 5000                                                -- geocoding errors above 5km
    AND (price * 1.0 / NULLIF(built_surface, 0)) BETWEEN 500 AND 5000;       -- sane price/sqm range


-- =====================================================================
-- STEP 2 — Clean the OFFERS table
-- =====================================================================
-- Same logic as sales, but offers doesn't have subway_dist, furnished,
-- heater_owner, or updated_at columns.
-- =====================================================================

CREATE OR REPLACE VIEW vw_offers AS
SELECT
    id,
    TRIM(location)      AS location,
    TRIM(location_area) AS location_area,
    seller_type,
    type,
    price,
    built_surface,
    useful_surface,
    rooms_count,
    construction_year,
    level,
    max_level,
    COALESCE(garages_count,      0) AS garages_count,
    COALESCE(parking_lots_count, 0) AS parking_lots_count,
    COALESCE(balconies_count,    0) AS balconies_count,
    COALESCE(kitchens_count,     0) AS kitchens_count,
    COALESCE(bathrooms_count,    0) AS bathrooms_count,
    
    price * 1.0 / NULLIF(built_surface, 0) AS price_per_sqm,
    
    CASE
        WHEN construction_year IS NULL    THEN 'Unknown'
        WHEN construction_year < 1977     THEN 'Before 1977'
        WHEN construction_year <= 1990    THEN '1977-1990'
        WHEN construction_year <= 2010    THEN '1990-2010'
        ELSE 'After 2010'
    END AS construction_era,
    
    'Offer' AS market_type

FROM house_offers_raw
WHERE
    price > 0
    AND built_surface  > 15
    AND useful_surface > 0
    AND (price * 1.0 / NULLIF(built_surface, 0)) BETWEEN 500 AND 5000;


-- =====================================================================
-- STEP 3 — Clean the RENTALS table
-- =====================================================================
-- Rentals are monthly prices in EUR, so the valid range is different:
-- realistic monthly rent in Bucharest is 100–5000 EUR.
-- Below 100 or above 5000 is almost always a data error
-- (likely RON instead of EUR, or a typo).
-- =====================================================================

CREATE OR REPLACE VIEW vw_rentals AS
SELECT
    id,
    TRIM(location)      AS location,
    TRIM(location_area) AS location_area,
    price,                                              -- monthly rent in EUR
    built_surface,
    useful_surface,
    rooms_count,
    construction_year,
    level,
    max_level,
    COALESCE(garages_count,      0) AS garages_count,
    COALESCE(parking_lots_count, 0) AS parking_lots_count,
    COALESCE(balconies_count,    0) AS balconies_count,
    COALESCE(kitchens_count,     0) AS kitchens_count,
    COALESCE(bathrooms_count,    0) AS bathrooms_count,
    
    -- Here it's RENT per sqm (monthly), not sale price per sqm.
    price * 1.0 / NULLIF(built_surface, 0) AS rent_per_sqm,
    
    'Rental' AS market_type

FROM house_rentals_raw
WHERE
    price BETWEEN 100 AND 5000     -- realistic monthly rent range
    AND built_surface  > 15
    AND useful_surface > 0;


-- =====================================================================
-- STEP 4 — Build the Dim_zone dimension table
-- =====================================================================
-- A dimension table holds the unique values of an attribute you'll
-- filter or group by — here, neighborhoods.
--
-- UNION combines the area lists from all three sources and
-- automatically removes duplicates. (UNION ALL keeps duplicates;
-- we don't want that.)
-- =====================================================================

CREATE OR REPLACE VIEW dim_zone AS
SELECT DISTINCT TRIM(location_area) AS areas
FROM house_offers_raw
WHERE location_area IS NOT NULL

UNION

SELECT DISTINCT TRIM(location_area) AS areas
FROM house_sales_raw
WHERE location_area IS NOT NULL

UNION

SELECT DISTINCT TRIM(location_area) AS areas
FROM house_rentals_raw
WHERE location_area IS NOT NULL;


-- =====================================================================
-- STEP 5 — Optional sanity checks
-- =====================================================================
-- Run these after creating the views to verify everything looks right.
-- Compare against the Power BI dashboard for cross-validation.
-- =====================================================================

-- 5.1 — Row counts after cleaning
-- SELECT 'sales' AS source, COUNT(*) FROM vw_sales
-- UNION ALL
-- SELECT 'offers',           COUNT(*) FROM vw_offers
-- UNION ALL
-- SELECT 'rentals',          COUNT(*) FROM vw_rentals;

-- 5.2 — Top 10 most expensive zones (matches "Most Expensive 10" in Power BI)
-- SELECT
--     location_area,
--     ROUND(AVG(price_per_sqm)::numeric, 2) AS avg_price_per_sqm,
--     COUNT(*) AS sales_count
-- FROM vw_sales
-- GROUP BY location_area
-- HAVING COUNT(*) >= 15
-- ORDER BY avg_price_per_sqm DESC
-- LIMIT 10;

-- 5.3 — Rental yield by zone (gross annual yield, %)
-- SELECT
--     z.areas AS zone,
--     ROUND(AVG(s.price_per_sqm)::numeric, 0)        AS avg_sale_price_per_sqm,
--     ROUND(AVG(r.rent_per_sqm)::numeric, 2)         AS avg_rent_per_sqm,
--     ROUND(
--         (AVG(r.rent_per_sqm) * 12 / AVG(s.price_per_sqm) * 100)::numeric,
--         2
--     ) AS rental_yield_pct
-- FROM dim_zone z
-- LEFT JOIN vw_sales   s ON s.location_area = z.areas
-- LEFT JOIN vw_rentals r ON r.location_area = z.areas
-- GROUP BY z.areas
-- HAVING COUNT(DISTINCT s.id) >= 15
--    AND COUNT(DISTINCT r.id) >= 15
-- ORDER BY rental_yield_pct DESC
-- LIMIT 10;
