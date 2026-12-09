-- Recipients: synthetic delivery addresses spread over the populated H3 cells in
-- proportion to residents. Points are random inside each cell (seeded), and the
-- dwelling type follows the cell's density. Reads gen.run_parameter.
INSERT INTO ops.recipient (lat, lon, dwelling_type)
WITH parameter AS (
    SELECT * FROM gen.run_parameter
),
cell AS (
    SELECT c.h3_cell,
           round(p.recipients * c.population / sum(c.population) OVER ())::integer AS recipients,
           c.population / h3_cell_area(c.h3_cell, 'km^2') AS density,
           row_number() OVER (ORDER BY c.h3_cell) AS cell_number
    FROM ref.zone_h3_cell AS c
    CROSS JOIN parameter AS p
    WHERE c.population > 0
),
point AS (
    SELECT cell.h3_cell, cell.density, d.path[1] AS point_number, d.geom
    FROM cell
    CROSS JOIN parameter AS p
    -- One seed per cell, so cells with the same number of points get different patterns.
    CROSS JOIN LATERAL ST_Dump(ST_GeneratePoints(
        h3_cell_to_boundary_geometry(cell.h3_cell), cell.recipients,
        (p.seed * 100000 + cell.cell_number)::integer)) AS d
    WHERE cell.recipients > 0
)
SELECT ST_Y(pt.geom), ST_X(pt.geom),
       CASE WHEN gen.uniform(p.seed, 'dwelling', pt.h3_cell::text || ':' || pt.point_number)
                 < greatest(least(p.apartment_at_low, p.apartment_at_high),
                            least(greatest(p.apartment_at_low, p.apartment_at_high),
                                  p.apartment_at_low + (p.apartment_at_high - p.apartment_at_low)
                                      * (pt.density - p.apartment_low_density)
                                      / (p.apartment_high_density - p.apartment_low_density)))
            THEN 'apartment' ELSE 'house' END
FROM point AS pt
CROSS JOIN parameter AS p
ORDER BY pt.h3_cell, pt.point_number;
