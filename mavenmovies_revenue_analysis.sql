USE mavenmovies;

WITH CategoryPerformance AS (
    -- Step 1: 7 Tables ko join karke store aur category wise metrics nikalna
    SELECT 
        s.store_id,
        CONCAT(ci.city, ', ', co.country) AS store_location,
        cat.name AS category_name,
        COUNT(DISTINCT r.rental_id) AS total_rentals,
        COUNT(DISTINCT r.customer_id) AS unique_customers,
        SUM(p.amount) AS total_revenue,
        ROUND(AVG(p.amount), 2) AS avg_payment_per_rental,
        SUM(CASE WHEN f.rating IN ('R', 'NC-17') THEN p.amount ELSE 0 END) AS mature_content_revenue
    FROM payment p
    INNER JOIN rental r       ON p.rental_id = r.rental_id
    INNER JOIN inventory i    ON r.inventory_id = i.inventory_id
    INNER JOIN store s        ON i.store_id = s.store_id
    INNER JOIN address a      ON s.address_id = a.address_id
    INNER JOIN city ci        ON a.city_id = ci.city_id
    INNER JOIN country co     ON ci.country_id = co.country_id
    INNER JOIN film f         ON i.film_id = f.film_id
    INNER JOIN film_category fc ON f.film_id = fc.film_id
    INNER JOIN category cat   ON fc.category_id = cat.category_id
    GROUP BY s.store_id, store_location, cat.name
),
TopFilmByCategory AS (
    -- Step 2: Har store & category ki #1 highest-grossing film nikalna
    SELECT 
        i.store_id,
        cat.name AS category_name,
        f.title AS top_film_title,
        SUM(p.amount) AS top_film_revenue,
        ROW_NUMBER() OVER (
            PARTITION BY i.store_id, cat.name 
            ORDER BY SUM(p.amount) DESC, f.title ASC
        ) AS film_rnk
    FROM payment p
    INNER JOIN rental r       ON p.rental_id = r.rental_id
    INNER JOIN inventory i    ON r.inventory_id = i.inventory_id
    INNER JOIN film f         ON i.film_id = f.film_id
    INNER JOIN film_category fc ON f.film_id = fc.film_id
    INNER JOIN category cat   ON fc.category_id = cat.category_id
    GROUP BY i.store_id, cat.name, f.title
),
StoreAnalytics AS (
    -- Step 3: Window Functions se Rank, % Share, Running Total aur LAG difference calculate karna
    SELECT 
        cp.store_id,
        cp.store_location,
        cp.category_name,
        cp.total_rentals,
        cp.unique_customers,
        cp.total_revenue,
        cp.avg_payment_per_rental,
        ROUND(
            (cp.mature_content_revenue / NULLIF(cp.total_revenue, 0)) * 100, 2
        ) AS mature_rev_pct,
        ROUND(
            (cp.total_revenue / SUM(cp.total_revenue) OVER (PARTITION BY cp.store_id)) * 100, 2
        ) AS store_rev_share_pct,
        DENSE_RANK() OVER (
            PARTITION BY cp.store_id 
            ORDER BY cp.total_revenue DESC
        ) AS category_rank,
        ROUND(
            LAG(cp.total_revenue) OVER (
                PARTITION BY cp.store_id 
                ORDER BY cp.total_revenue DESC
            ) - cp.total_revenue, 2
        ) AS gap_from_prev_rank,
        SUM(cp.total_revenue) OVER (
            PARTITION BY cp.store_id 
            ORDER BY cp.total_revenue DESC
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS running_store_revenue,
        tf.top_film_title,
        tf.top_film_revenue
    FROM CategoryPerformance cp
    LEFT JOIN TopFilmByCategory tf 
        ON cp.store_id = tf.store_id 
       AND cp.category_name = tf.category_name 
       AND tf.film_rnk = 1
)
-- Step 4: Final Executive Report Output
SELECT 
    store_location AS `Store`,
    category_rank AS `Rank`,
    category_name AS `Category`,
    total_rentals AS `Rentals`,
    unique_customers AS `Customers`,
    CONCAT('$', FORMAT(total_revenue, 2)) AS `Total Revenue`,
    CONCAT('$', FORMAT(avg_payment_per_rental, 2)) AS `Avg Ticket`,
    CONCAT(store_rev_share_pct, '%') AS `Store Share %`,
    CONCAT(mature_rev_pct, '%') AS `Mature (R/NC-17) %`,
    IFNULL(CONCAT('$', FORMAT(gap_from_prev_rank, 2)), '— (Leader)') AS `Gap vs Prev Rank`,
    CONCAT('$', FORMAT(running_store_revenue, 2)) AS `Cumulative Rev`,
    CONCAT(top_film_title, ' ($', FORMAT(top_film_revenue, 2), ')') AS `Top Performing Film`
FROM StoreAnalytics
ORDER BY store_id ASC, category_rank ASC;
