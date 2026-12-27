CREATE TABLE Suppliers (
  SupplierId   INT IDENTITY(1,1) PRIMARY KEY,
  SupplierName NVARCHAR(200) NOT NULL,
  ContactEmail NVARCHAR(200),
  LeadTimeDays INT NOT NULL DEFAULT 3
);

CREATE TABLE Products (
  ProductId    INT IDENTITY(1,1) PRIMARY KEY,
  ProductName  NVARCHAR(200) NOT NULL,
  SKU          NVARCHAR(50) NOT NULL UNIQUE,
  CurrentStock INT NOT NULL DEFAULT 0,
  MinimumStock INT NOT NULL DEFAULT 10,
  UnitCost     DECIMAL(10,2),
  SupplierId   INT REFERENCES Suppliers(SupplierId),
  LastSaleDate DATETIME2
);

CREATE TABLE StockMovements (
  MovementId   INT IDENTITY(1,1) PRIMARY KEY,
  ProductId    INT NOT NULL REFERENCES Products(ProductId),
  MovementType NVARCHAR(20) NOT NULL,
  Quantity     INT NOT NULL,
  Reference    NVARCHAR(100) NOT NULL,
  MovedAt      DATETIME2 NOT NULL DEFAULT GETUTCDATE()
);

-- The same sale can only be recorded once
CREATE UNIQUE INDEX UX_OneRowPerSale
  ON StockMovements (Reference) WHERE MovementType = 'SALE';
