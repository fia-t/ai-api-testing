# ai-api-testing

[![API regression (Newman)](https://github.com/fia-t/ai-api-testing/actions/workflows/newman.yml/badge.svg)](https://github.com/fia-t/ai-api-testing/actions/workflows/newman.yml)

API-регресія для публічного [Swagger Petstore](https://petstore3.swagger.io) (OpenAPI 3.0, `https://petstore3.swagger.io/api/v3`).

**Останній HTML-звіт:** https://fia-t.github.io/ai-api-testing/

## Що всередині

```
collections/petstore-collection.json   Postman Collection v2.1
.github/workflows/newman.yml           CI: Jira gate, прогін Newman, звіти, публікація на GitHub Pages
scripts/jira-gate.sh                   перевірка Jira перед регресією (вхід + пошук тікетів)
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

Workflow [`API regression (Newman)`](.github/workflows/newman.yml) запускається так:

| Подія | `jira-gate` | `newman` | `publish-report` |
|-------|-------------|----------|------------------|
| `schedule`: щопонеділка о 07:00 UTC | так | лише якщо gate знайшов тікети | лише якщо newman справді відпрацював |
| `workflow_dispatch` з `jira_gate = true` | так | лише якщо gate знайшов тікети | лише якщо newman справді відпрацював |
| `workflow_dispatch` без прапорця | ні | так | лише якщо newman справді відпрацював |
| `push` у `main` (змінилися `collections/**`, `scripts/jira-gate.sh` або workflow) | ні | так | лише якщо newman справді відпрацював |

Ручний запуск: **Actions → API regression (Newman) → Run workflow** (прапорець *Check Jira first*), або з терміналу:

```bash
gh workflow run newman.yml -R fia-t/ai-api-testing
```

```bash
gh workflow run newman.yml -R fia-t/ai-api-testing -f jira_gate=true
```

| Job | Що робить |
|-----|-----------|
| `jira-gate` | [`scripts/jira-gate.sh`](scripts/jira-gate.sh): перевіряє вхід у Jira, шукає тікети, пише їх з посиланнями в summary запуску. |
| `newman` | Node 20, `newman@6` + `newman-reporter-htmlextra@1`; репортери `cli`, `json`, `htmlextra`. Завантажує артефакти `newman-report` (JSON) і `newman-html-report` (HTML), зберігаються 30 днів. |
| `publish-report` | Лише на `main` і лише коли Newman створив звіт: публікує HTML-звіт на GitHub Pages через `actions/deploy-pages`. |

Звіт публікується, **навіть коли assertions падають**: крок Newman має `continue-on-error`, а job `newman` позначається червоним уже після завантаження звітів. Тож прогін із падіннями лишається червоним, а свіжий звіт уже на Pages. Якщо Newman не запускався (gate не знайшов тікетів) або впав, не створивши звіту, Pages не оновлюється.

### Перевірка Jira перед регресією (`jira-gate`)

- **Jira:** `https://fiastiker.atlassian.net`. Це змінна `JIRA_BASE_URL` у workflow, не секрет.
- **JQL** (змінна `JIRA_JQL`): `project = KAN AND labels = "api-testing" AND status = "Ready for QA"`. Написання лейбла і статусу звірено з Jira.
- **Крок 1. Перевірка входу:** `GET /rest/api/3/myself`. Gate падає з явною помилкою, якщо відповідь не 200 або це не справжній активний користувач. Jira може відповісти анонімно (200 і 0 тікетів), тож без цієї перевірки зламаний токен виглядав би як «немає тікетів».
- **Крок 2. Пошук:** `POST /rest/api/3/search/jql`, з пагінацією. Знайдені тікети з посиланнями пишуться в summary запуску.
- **Без секретів** gate падає, і запуск за розкладом стає червоним, а не пропускається мовчки.
- **Тікетів немає:** gate зелений, `newman` і `publish-report` пропущені, у summary «regression skipped».

Секрети репозиторію (Settings → Secrets and variables → Actions):

| Секрет | Значення |
|--------|----------|
| `JIRA_EMAIL` | email Atlassian-акаунта, яким ви входите в `fiastiker.atlassian.net` і яким створено токен |
| `JIRA_API_TOKEN` | API-токен цього акаунта: https://id.atlassian.com/manage-profile/security/api-tokens → **Create API token** (без scopes) |

```bash
gh secret set JIRA_EMAIL -R fia-t/ai-api-testing
```

```bash
gh secret set JIRA_API_TOKEN -R fia-t/ai-api-testing
```

Кожна команда попросить вставити значення. Воно не потрапить в історію shell.

API-токен Atlassian має строк дії. Перевипустіть його до закінчення строку й оновіть `JIRA_API_TOKEN`, інакше запуск за розкладом почне падати на кроці перевірки входу.

Pages налаштовано з джерелом **GitHub Actions** (Settings → Pages → Build and deployment → Source). Звіт: https://fia-t.github.io/ai-api-testing/ — після кожного прогону на `main` там лежить звіт останнього прогону.

## Примітки

- Petstore — спільний публічний стенд. Його можуть перезапускати, і тоді прогін може впасти не через регресію. Перезапустіть прогін, перш ніж заводити баг.
- Якщо якась перевірка падає, Newman усе одно доходить до кроку *Delete pet*, тож тестовий запис видаляється.
