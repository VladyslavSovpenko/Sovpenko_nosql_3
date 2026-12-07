// part2_load.cypher — завантаження MovieLens 1M у Neo4j
// Запуск: docker exec -i neo4j_movielens cypher-shell -u neo4j -p password123 < queries/part2_load.cypher

// ---------------------------------------------------------------------------
// 0. Обмеження унікальності (= індекси) — ДО завантаження.
//    Кожне обмеження створює індекс, тож MERGE за ключем шукає вузол через
//    індекс, а не скануванням усіх вузлів мітки; заодно база сама не дасть
//    створити дубль userId / movieId / назви жанру.
// ---------------------------------------------------------------------------
CREATE CONSTRAINT user_id IF NOT EXISTS FOR (u:User) REQUIRE u.userId IS UNIQUE;
CREATE CONSTRAINT movie_id IF NOT EXISTS FOR (m:Movie) REQUIRE m.movieId IS UNIQUE;
CREATE CONSTRAINT genre_name IF NOT EXISTS FOR (g:Genre) REQUIRE g.name IS UNIQUE;
// Індекс за властивістю ребра — для фільтрів на кшталт r.rating = 5 у частині 3
CREATE INDEX rated_rating IF NOT EXISTS FOR ()-[r:RATED]-() ON (r.rating);
CALL db.awaitIndexes(300);

// ---------------------------------------------------------------------------
// 1. Користувачі (6 040 рядків — одна транзакція)
// ---------------------------------------------------------------------------
LOAD CSV WITH HEADERS FROM 'file:///users.csv' AS row
MERGE (u:User {userId: toInteger(row.userId)})
SET u.gender     = row.gender,
    u.age        = toInteger(row.age),
    u.occupation = toInteger(row.occupation);

// ---------------------------------------------------------------------------
// 2. Фільми + жанри. Назва в MovieLens має вигляд "Toy Story (1995)":
//    рік виносимо в окрему числову властивість, щоб фільтрувати за ним.
//    genres = "Animation|Children's|Comedy" -> окремі вузли Genre.
// ---------------------------------------------------------------------------
LOAD CSV WITH HEADERS FROM 'file:///movies.csv' AS row
WITH row, trim(row.title) AS t
MERGE (m:Movie {movieId: toInteger(row.movieId)})
SET m.title = trim(substring(t, 0, size(t) - 7)),
    m.year  = toInteger(substring(t, size(t) - 5, 4))
WITH m, row
UNWIND split(row.genres, '|') AS genreName
MERGE (g:Genre {name: genreName})
MERGE (m)-[:HAS_GENRE]->(g);

// ---------------------------------------------------------------------------
// 3. Оцінки — ~1 млн ребер, тому батчами через apoc.periodic.iterate.
//    Вузли вже існують, тож у тілі MATCH (а не MERGE) по індексованих ключах;
//    MERGE на самому ребрі — щоб повторний запуск не створив дублікатів.
//    parallel: false — два батчі могли б одночасно взяти блокування на
//    одного й того самого користувача і впасти з deadlock.
// ---------------------------------------------------------------------------
CALL apoc.periodic.iterate(
  "LOAD CSV WITH HEADERS FROM 'file:///ratings.csv' AS row RETURN row",
  "MATCH (u:User  {userId:  toInteger(row.userId)})
   MATCH (m:Movie {movieId: toInteger(row.movieId)})
   MERGE (u)-[r:RATED]->(m)
   SET r.rating = toInteger(row.rating), r.timestamp = toInteger(row.timestamp)",
  {batchSize: 10000, parallel: false}
)
YIELD batches, total, timeTaken, failedOperations, errorMessages
RETURN batches, total, timeTaken, failedOperations, errorMessages;

// ---------------------------------------------------------------------------
// 4. Перевірка
// ---------------------------------------------------------------------------
MATCH (u:User) RETURN count(u) AS users;
MATCH (m:Movie) RETURN count(m) AS movies;
MATCH (g:Genre) RETURN count(g) AS genres;
MATCH ()-[r:RATED]->() RETURN count(r) AS ratings;
MATCH ()-[h:HAS_GENRE]->() RETURN count(h) AS has_genre;
// Дублікати ребер: має бути 0
MATCH (u:User)-[r:RATED]->(m:Movie)
WITH u, m, count(r) AS c WHERE c > 1
RETURN count(*) AS duplicate_ratings;
SHOW CONSTRAINTS YIELD name, labelsOrTypes, properties RETURN name, labelsOrTypes, properties;
