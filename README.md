# ai-api-testing

API-регресія для публічного [Swagger Petstore](https://petstore3.swagger.io) (OpenAPI 3.0, `https://petstore3.swagger.io/api/v3`).

## Що всередині

```
collections/petstore-collection.json   Postman Collection v2.1
results/                                машиночитні результати прогонів (JUnit/JSON) — у git не потрапляють
reports/                                HTML-звіти — у git не потрапляють
```

Колекція проходить повний життєвий цикл тварини (pet):

| # | Запит | Ендпоінт | Очікуваний статус (за OpenAPI) |
|---|-------|----------|-------------------------------|
| 1 | Create pet | `POST /pet` | 200 |
| 2 | Get pet | `GET /pet/{petId}` | 200 |
| 3 | Update pet | `PUT /pet` | 200 |
| 4 | Get updated pet | `GET /pet/{petId}` | 200 |
| 5 | Delete pet | `DELETE /pet/{petId}` | 200 |
| 6 | Verify deletion | `GET /pet/{petId}` | 404 |

Кожен запит перевіряє:
- **статус**: код відповіді з документації OpenAPI;
- **схему**: відповідь звіряється з `components.schemas.Pet` зі специфікації (у відповіді `id` обов'язковий);
- **узгодженість даних**: `id`, `name`, `status`, `category`, `photoUrls`, `tags` у відповіді збігаються з надісланими або збереженими даними.

**Тестові дані.** Фіксованих даних немає. Pre-request запиту *Create pet* генерує унікальний `petId` (поточний час у мс × 1000 + випадкове число) і унікальні ім'я, категорію, тег і фото. *Update pet* змінює всі ці поля.

**Прибирання.** Крок *Delete pet* видаляє створений запис, а *Verify deletion* перевіряє, що його більше немає, і очищає змінні прогону.

**Змінні колекції.**
- `baseUrl`: за замовчуванням `https://petstore3.swagger.io/api/v3`.
- `petSchema`: JSON-схема Pet зі специфікації.
- Решта змінних заповнюються під час прогону.

## Як запустити

### Newman (CLI)

Потрібен Node.js 18 або новіший.

```bash
npx newman@6 run collections/petstore-collection.json
```

Зі звітами в `results/`:

```bash
npx newman@6 run collections/petstore-collection.json \
  --reporters cli,junit,json \
  --reporter-junit-export results/petstore-junit.xml \
  --reporter-json-export results/petstore-run.json
```

HTML-звіт у `reports/`:

```bash
npx -p newman@6 -p newman-reporter-htmlextra newman run collections/petstore-collection.json \
  --reporters cli,htmlextra --reporter-htmlextra-export reports/petstore-report.html
```

Інший стенд:

```bash
npx newman@6 run collections/petstore-collection.json --env-var "baseUrl=http://localhost:8080/api/v3"
```

### Postman

Import → `collections/petstore-collection.json` → **Run collection**. Запити мають іти по порядку (1 → 6), бо кожен крок використовує дані попереднього.

## Примітки

- Petstore — спільний публічний стенд. Його можуть перезапускати, і тоді прогін може впасти не через регресію. Перезапустіть прогін, перш ніж заводити баг.
- Якщо якась перевірка падає, Newman усе одно доходить до кроку *Delete pet*, тож тестовий запис видаляється.
