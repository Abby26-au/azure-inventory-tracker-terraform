import json
import logging
import os

import azure.functions as func
import pyodbc


def read_sale(raw):
    """Turn the message into three values, and reject anything incomplete."""
    sale = json.loads(raw)
    sale_id = sale["sale_id"]
    product_id = sale["product_id"]
    quantity = sale["quantity"]
    if not isinstance(sale_id, str) or not sale_id.strip():
        raise ValueError("sale_id must be text")
    if type(product_id) is not int or type(quantity) is not int or quantity < 1:
        raise ValueError("product_id and quantity must be whole numbers, quantity 1 or more")
    return sale_id, product_id, quantity


def main(msg: func.ServiceBusMessage):
    # If anything below raises an error, Service Bus delivers the message again.
    # After 3 failed tries it goes to the dead-letter queue.
    sale_id, product_id, quantity = read_sale(msg.get_body().decode("utf-8"))

    conn = pyodbc.connect(os.environ["SqlConnectionString"])
    try:
        cursor = conn.cursor()

        # 1. Lower the stock count
        cursor.execute(
            "UPDATE Products SET CurrentStock = CurrentStock - ?, "
            "LastSaleDate = GETUTCDATE() WHERE ProductId = ?",
            quantity, product_id)
        if cursor.rowcount == 0:
            raise ValueError(f"No product has ID {product_id}")

        # 2. Write the sale in the history. The database refuses a repeated sale ID
        try:
            cursor.execute(
                "INSERT INTO StockMovements "
                "(ProductId, MovementType, Quantity, Reference, MovedAt) "
                "VALUES (?, 'SALE', ?, ?, GETUTCDATE())",
                product_id, quantity, sale_id)
        except pyodbc.IntegrityError:
            conn.rollback()
            logging.warning("DUPLICATE SALE %s ignored, stock not changed", sale_id)
            return

        # 3. Check the new level
        cursor.execute(
            "SELECT ProductName, CurrentStock, MinimumStock "
            "FROM Products WHERE ProductId = ?", product_id)
        name, stock, minimum = cursor.fetchone()

        # 4. Save steps 1 and 2 together
        conn.commit()
        logging.info("SALE OK %s: %s x %s, %s left", sale_id, quantity, name, stock)
        if stock <= minimum:
            logging.warning("LOW STOCK %s: %s left, minimum %s", name, stock, minimum)
    except Exception:
        conn.rollback()
        logging.exception("SALE FAILED %s", sale_id)
        raise
    finally:
        conn.close()
