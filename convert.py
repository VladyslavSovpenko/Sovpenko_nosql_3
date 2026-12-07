# convert.py — запустіть один раз перед завантаженням.
# MovieLens 1M: роздільник "::", кодування Latin-1 -> CSV з комою, UTF-8, у папку import/
import csv
import os
import sys

SRC = sys.argv[1] if len(sys.argv) > 1 else "ml-1m"
os.makedirs("import", exist_ok=True)


def convert(name: str, header: list[str], take: int | None = None) -> int:
    rows = 0
    with open(os.path.join(SRC, f"{name}.dat"), encoding="latin-1") as f_in, \
            open(f"import/{name}.csv", "w", newline="", encoding="utf-8") as f_out:
        writer = csv.writer(f_out)
        writer.writerow(header)
        for line in f_in:
            parts = line.strip().split("::")
            writer.writerow(parts[:take] if take else parts)
            rows += 1
    return rows


# movies.dat: MovieID::Title::Genres
print("movies: ", convert("movies", ["movieId", "title", "genres"]))
# ratings.dat: UserID::MovieID::Rating::Timestamp
print("ratings:", convert("ratings", ["userId", "movieId", "rating", "timestamp"]))
# users.dat: UserID::Gender::Age::Occupation::Zip — zip не потрібен
print("users:  ", convert("users", ["userId", "gender", "age", "occupation"], take=4))
