INSERT INTO Suppliers (SupplierName, ContactEmail, LeadTimeDays)
VALUES ('Primary Supplier Co', 'orders@supplier.example', 3),
       ('Backup Supplier Inc', 'supply@backup.example', 7);

INSERT INTO Products (ProductName, SKU, CurrentStock, MinimumStock, UnitCost, SupplierId)
VALUES ('Laptop',         'LAP-001', 15,  5, 899.99, 1),
       ('Wireless Mouse', 'MSE-001',  8, 10,  29.99, 1),
       ('USB-C Hub',      'HUB-001',  3, 10,  49.99, 2),
       ('Monitor',        'MON-001', 12,  5, 299.99, 1),
       ('Keyboard',       'KEY-001', 20,  8,  79.99, 1);

-- Made-up sales history, so there is a pattern to analyze.
-- Pattern: Quantity sold every EveryDays days, over the last 29 days.
INSERT INTO StockMovements (ProductId, MovementType, Quantity, Reference, MovedAt)
SELECT p.ProductId, 'SALE', s.Quantity,
       CONCAT('SAMPLE-', p.SKU, '-', d.DaysAgo),
       DATEADD(day, -d.DaysAgo, GETUTCDATE())
FROM (VALUES ('LAP-001', 1, 2), ('MSE-001', 2, 1), ('HUB-001', 1, 1),
             ('MON-001', 1, 3), ('KEY-001', 1, 15)) AS s (SKU, Quantity, EveryDays)
JOIN Products p ON p.SKU = s.SKU
CROSS JOIN (SELECT TOP (29) ROW_NUMBER() OVER (ORDER BY object_id) AS DaysAgo
            FROM sys.all_objects) AS d
WHERE d.DaysAgo % s.EveryDays = 0;
