# ai-api-testing

[![API regression (Newman)](https://github.com/fia-t/ai-api-testing/actions/workflows/newman.yml/badge.svg)](https://github.com/fia-t/ai-api-testing/actions/workflows/newman.yml)

API-регресія для публічного [Swagger Petstore](https://petstore3.swagger.io) (OpenAPI 3.0, `https://petstore3.swagger.io/api/v3`).

**Останній HTML-звіт:** https://fia-t.github.io/ai-api-testing/

## Що всередині

```
collections/petstore-collection.json   Postman Collection v2.1
.github/workflows/newman.yml           CI: прогін Newman, звіти, публікація на GitHub Pages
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

HTML-звіт у `reports/` (той самий репортер, що й у CI):

```bash
npx -p newman@6 -p newman-reporter-htmlextra@1 newman run collections/petstore-collection.json \
  --reporters cli,htmlextra --reporter-htmlextra-export reports/index.html
```

Інший стенд:

```bash
npx newman@6 run collections/petstore-collection.json --env-var "baseUrl=http://localhost:8080/api/v3"
```

### Postman

Import → `collections/petstore-collection.json` → **Run collection**. Запити мають іти по порядку (1 → 6), бо кожен крок використовує дані попереднього.

### GitHub Actions

Workflow [`API regression (Newman)`](.github/workflows/newman.yml) запускається:
- на push у `main`, коли змінюється колекція (`collections/**`) або сам workflow;
- вручну: **Actions → API regression (Newman) → Run workflow** або `gh workflow run newman.yml`.

Що робить:

| Job | Кроки |
|-----|-------|
| `newman` | Node 20, `newman@6` + `newman-reporter-htmlextra@1`; репортери `cli`, `json`, `htmlextra`. Завантажує артефакти `newman-report` (JSON) і `newman-html-report` (HTML), зберігаються 30 днів. |
| `deploy-pages` | Лише на `main`: публікує HTML-звіт на GitHub Pages через `actions/deploy-pages`. |

Звіт публікується, **навіть коли assertions падають**: крок Newman має `continue-on-error`, а job `newman` позначається червоним уже після завантаження звітів. Тож прогін із падіннями лишається червоним, а свіжий звіт уже на Pages.

Pages налаштовано з джерелом **GitHub Actions** (Settings → Pages → Build and deployment → Source). Звіт: https://fia-t.github.io/ai-api-testing/ — після кожного прогону на `main` там лежить звіт останнього прогону.

## Примітки

- Petstore — спільний публічний стенд. Його можуть перезапускати, і тоді прогін може впасти не через регресію. Перезапустіть прогін, перш ніж заводити баг.
- Якщо якась перевірка падає, Newman усе одно доходить до кроку *Delete pet*, тож тестовий запис видаляється.
