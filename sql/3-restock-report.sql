-- A view is a saved query. SQL does the math here, so the AI never has to.
CREATE VIEW RestockReport AS
SELECT x.ProductName, x.CurrentStock, x.MinimumStock, x.SupplierName, x.LeadTimeDays,
       x.UnitsSold30Days,
       CAST(x.CurrentStock / NULLIF(x.PerDay, 0) AS DECIMAL(10,1)) AS DaysLeft,
       CASE WHEN x.CurrentStock <= x.PerDay * x.LeadTimeDays + x.MinimumStock
            THEN 'ORDER' ELSE 'OK' END AS Decision,
       CASE WHEN x.CurrentStock <= x.PerDay * x.LeadTimeDays + x.MinimumStock
            THEN CAST(CEILING(x.PerDay * (x.LeadTimeDays + 14)) AS INT)
                 + x.MinimumStock - x.CurrentStock
            ELSE 0 END AS SuggestedOrder
FROM (SELECT p.ProductName, p.CurrentStock, p.MinimumStock, s.SupplierName, s.LeadTimeDays,
             COALESCE(SUM(m.Quantity), 0) AS UnitsSold30Days,
             COALESCE(SUM(m.Quantity), 0) / 30.0 AS PerDay
      FROM Products p
      JOIN Suppliers s ON s.SupplierId = p.SupplierId
      LEFT JOIN StockMovements m
        ON m.ProductId = p.ProductId AND m.MovementType = 'SALE'
       AND m.MovedAt >= DATEADD(day, -30, GETUTCDATE())
      GROUP BY p.ProductName, p.CurrentStock, p.MinimumStock,
               s.SupplierName, s.LeadTimeDays) AS x;
