CREATE TABLE IF NOT EXISTS users (
 id INTEGER PRIMARY KEY, login TEXT NOT NULL, login_key TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL,
 role TEXT NOT NULL CHECK(role IN ('Customer','Admin'))
);
CREATE TABLE IF NOT EXISTS categories (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE);
CREATE TABLE IF NOT EXISTS products (
 id INTEGER PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL,
 category_id INTEGER NOT NULL REFERENCES categories(id), price_cents INTEGER NOT NULL CHECK(price_cents > 0),
 image TEXT NOT NULL, stock INTEGER NOT NULL CHECK(stock >= 0), pack_size INTEGER NOT NULL CHECK(pack_size > 0),
 available INTEGER NOT NULL CHECK(available IN (0,1))
);
CREATE TABLE IF NOT EXISTS pickup_points (
 id INTEGER PRIMARY KEY, name TEXT NOT NULL, address TEXT NOT NULL, active INTEGER NOT NULL CHECK(active IN (0,1))
);
CREATE TABLE IF NOT EXISTS cart (
 user_id INTEGER NOT NULL REFERENCES users(id), product_id INTEGER NOT NULL REFERENCES products(id),
 quantity INTEGER NOT NULL CHECK(quantity > 0), PRIMARY KEY(user_id,product_id)
);
CREATE TABLE IF NOT EXISTS favorites (
 user_id INTEGER NOT NULL REFERENCES users(id), product_id INTEGER NOT NULL REFERENCES products(id),
 PRIMARY KEY(user_id,product_id)
);
CREATE TABLE IF NOT EXISTS reviews (
 id INTEGER PRIMARY KEY, product_id INTEGER NOT NULL REFERENCES products(id), user_id INTEGER NOT NULL REFERENCES users(id),
 rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5), comment TEXT NOT NULL, created_at TEXT NOT NULL,
 UNIQUE(product_id,user_id)
);
CREATE TABLE IF NOT EXISTS orders (
 id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id), created_at TEXT NOT NULL,
 status TEXT NOT NULL CHECK(status IN ('Placed','Processing','InDelivery','Ready','Received','Cancelled')),
 method TEXT NOT NULL CHECK(method IN ('Delivery','Pickup')), delivery_address TEXT,
 pickup_id INTEGER REFERENCES pickup_points(id), pickup_location_at_purchase TEXT,
 CHECK ((method='Delivery' AND delivery_address IS NOT NULL AND pickup_id IS NULL AND pickup_location_at_purchase IS NULL)
     OR (method='Pickup' AND delivery_address IS NULL AND pickup_id IS NOT NULL AND pickup_location_at_purchase IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS order_items (
 order_id INTEGER NOT NULL REFERENCES orders(id), product_id INTEGER NOT NULL REFERENCES products(id),
 product_name_at_purchase TEXT NOT NULL, quantity INTEGER NOT NULL CHECK(quantity>0),
 unit_price_cents INTEGER NOT NULL CHECK(unit_price_cents>0), PRIMARY KEY(order_id,product_id)
);
CREATE VIEW IF NOT EXISTS order_totals AS
 SELECT order_id,SUM(quantity*unit_price_cents) AS total_cents FROM order_items GROUP BY order_id;
CREATE INDEX IF NOT EXISTS orders_owner ON orders(user_id, created_at);
CREATE INDEX IF NOT EXISTS reviews_product ON reviews(product_id);
INSERT OR IGNORE INTO categories VALUES (1,'Техника'),(2,'Канцелярия'),(3,'Освещение');
INSERT OR IGNORE INTO products VALUES
 (1,'Калькулятор Casio','Карманный научный калькулятор FX-502P для занятий и расчётов.',1,35000,'calc.jpg',18,1,1),
 (2,'Цветные скрепки','Скрепки с цветным покрытием для сортировки конспектов и документов.',2,19000,'clips.jpg',30,50,1),
 (3,'Настольная лампа','Лампа с шарнирной стойкой. Положение плафона можно менять.',3,65000,'lamp.jpg',12,1,1),
 (4,'Набор перьевых ручек','Четыре ручки с разной толщиной пера для записей и эскизов.',2,30000,'pens.jpg',25,4,1);
INSERT OR IGNORE INTO pickup_points VALUES
 (1,'Центральный','Москва, ул. Арбат, 12',1),(2,'Северный','Москва, ул. Лесная, 5',1);

-- Первое открытие существующей базы фиксирует только текущую цену.
CREATE TABLE IF NOT EXISTS price_history (
 id INTEGER PRIMARY KEY,
 product_id INTEGER NOT NULL REFERENCES products(id),
 price_cents INTEGER NOT NULL CHECK(price_cents > 0),
 recorded_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);
CREATE INDEX IF NOT EXISTS history_by_product ON price_history(product_id,id DESC);
INSERT INTO price_history(product_id,price_cents)
SELECT p.id,p.price_cents FROM products p
WHERE NOT EXISTS (SELECT 1 FROM price_history h WHERE h.product_id=p.id);
CREATE TRIGGER IF NOT EXISTS record_initial_price AFTER INSERT ON products
BEGIN
 INSERT INTO price_history(product_id,price_cents) VALUES(NEW.id,NEW.price_cents);
END;
CREATE TRIGGER IF NOT EXISTS record_price_change AFTER UPDATE OF price_cents ON products
WHEN NEW.price_cents <> OLD.price_cents
BEGIN
 INSERT INTO price_history(product_id,price_cents) VALUES(NEW.id,NEW.price_cents);
END;
