// Запросы к каталогу и хронология цен. Пользовательские значения передаются параметрами.
static class ProductSearch
{
    public static void Map(WebApplication app, Database db)
    {
        app.MapGet("/api/products", (string? search, int? categoryId, decimal? minPrice,
            decimal? maxPrice, bool? inStock, string? sort) =>
        {
            var low = Catalog.Cents(minPrice ?? 0, allowZero: true);
            var high = maxPrice.HasValue ? Catalog.Cents(maxPrice.Value, allowZero: true) : long.MaxValue;
            if (low > high) throw new ApiError(400, "Минимальная цена выше максимальной.");
            var order = sort switch
            {
                null or "" => "p.id",
                "price" => "p.price_cents, p.id",
                "expensive" => "p.price_cents DESC, p.id",
                "rating" => "rating DESC, review_count DESC, p.id",
                _ => throw new ApiError(400, "Неизвестный порядок сортировки.")
            };
            var filter = " WHERE p.price_cents BETWEEN ? AND ?";
            var values = new List<object?> { low, high };
            if (categoryId.HasValue)
            {
                filter += " AND p.category_id = ?";
                values.Add(categoryId.Value);
            }
            if (inStock == true)
                filter += " AND p.available = 1 AND p.stock > 0";

            // SQLite NOCASE не учитывает регистр кириллицы. Ищем все слова в любом порядке.
            var words = (search ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)
                .Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            var query = Catalog.ProductSelect + filter + " ORDER BY " + order;
            return Results.Ok(db.Read(sql => sql.Query(query, values.ToArray())
                .Where(row => words.All(word => row.Text("name").Contains(word, StringComparison.OrdinalIgnoreCase)))
                .Select(Catalog.MapProduct).ToArray()));
        });

        app.MapGet("/api/products/{id:int}/prices", (int id) => Results.Ok(db.Read(sql =>
        {
            var rows = sql.Query("""
                SELECT recorded_at,price_cents FROM price_history
                WHERE product_id=? ORDER BY id DESC LIMIT 10
                """, id);
            if (rows.Count == 0) throw new ApiError(404, "Товар не найден.");
            return rows.Select(row => new
            {
                recordedAt = row.Text("recorded_at"),
                price = row.Long("price_cents") / 100m
            }).ToArray();
        })));
    }
}
