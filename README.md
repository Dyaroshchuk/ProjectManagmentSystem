# PMIMP — Project Management on Salesforce

[![CI](https://github.com/Dyaroshchuk/ProjectManagmentSystem/actions/workflows/ci.yml/badge.svg?branch=master)](https://github.com/Dyaroshchuk/ProjectManagmentSystem/actions/workflows/ci.yml)

PMIMP is a Kanban project management app built natively on the Salesforce Platform.

- **Isolated workspaces** in one org: members see only the workspaces they belong to
  (Owner, Admin, Member, Viewer roles, enforced with Salesforce sharing).
- **Per-project workflows**: configurable statuses and allowed transitions, from
  starter templates (Simple, Software, Content).
- **Kanban board** on the Project record page with drag-and-drop and keyboard moves.
- **Work items with keys** like `PRJ-123`, one level of subtasks, soft delete.
- **Activity log** of every tracked change, written asynchronously via Platform Events.
- **API-first**: the LWC UI and the Apex REST API (`/v1/*`) share one service layer
  and return the same DTOs. Flow integration through invocable actions.

> **Status:** early development. The board (v0.1) is planned for February 2027 and
> the MVP for March 2027. See [Roadmap](#roadmap).

## Tech stack

Apex (lightweight Service / Domain / Selector layering, no external libraries) ·
Lightning Web Components · Platform Events · Custom Metadata · Apex REST ·
Salesforce CLI (`sf`) · GitHub Actions · Jest · Salesforce Code Analyzer.

Plain SFDX source — no managed package, no namespace.

## Getting started

### Prerequisites

- [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli) (`sf`) and
  the Code Analyzer plugin: `sf plugins install code-analyzer`
- Node.js LTS and npm
- A Dev Hub org (a free [Developer Edition](https://developer.salesforce.com/signup)
  with Dev Hub enabled under Setup → Dev Hub), authorized with
  `sf org login web --set-default-dev-hub --alias DevHub`

### Set up a scratch org

```bash
npm install
sf org create scratch -f config/project-scratch-def.json -a pmimp -d -y 7
sf project deploy start -o pmimp
npm run seed                      # demo users + sample data (rerunnable)
sf apex run -o pmimp -f scripts/apex/schedule-jobs.apex   # nightly maintenance job (once per org)
sf org open -o pmimp
```

### Develop and test

```bash
sf apex run test -o pmimp --test-level RunLocalTests --code-coverage --result-format human --wait 30
npm run test:unit                 # LWC Jest
npm run lint                      # ESLint for LWC
npm run prettier:verify           # formatting
npm run scan                      # Salesforce Code Analyzer
```

A pre-commit hook (Husky + lint-staged) formats staged files and runs related Jest tests.

## Scratch org and demo users

The scratch org is Developer edition (`config/project-scratch-def.json`). Platform
Events need no extra scratch org feature.

User licenses in a Developer-edition scratch org (measured 2026-11-24):

| License             | Total | Used by admin | Free |
| ------------------- | ----- | ------------- | ---- |
| Salesforce          | 2     | 1             | 1    |
| Salesforce Platform | 3     | 0             | 3    |

The scratch org admin plays the workspace **Owner**. `npm run seed` creates the
other demo users on the 4 free seats:

| Persona  | Username                                   | License             |
| -------- | ------------------------------------------ | ------------------- |
| Admin    | `pmimp.admin@<orgid>.pmimp.example.com`    | Salesforce Platform |
| Member   | `pmimp.member@<orgid>.pmimp.example.com`   | Salesforce Platform |
| Viewer   | `pmimp.viewer@<orgid>.pmimp.example.com`   | Salesforce Platform |
| Outsider | `pmimp.outsider@<orgid>.pmimp.example.com` | Salesforce          |

To log in as a demo user, set a password with
`sf org generate password -o pmimp --on-behalf-of <username>`, or use **Login** on
the user record in Setup.

## REST API

External clients call `https://<my-domain>/services/apexrest/v1/...` with OAuth 2.0
through the External Client App **PMIMP API** (deployed with the source). Calls run as
the signed-in user, so workspace roles and sharing apply exactly as in the UI.

- Scopes: `api`, `refresh_token`. PKCE is required, and so is the consumer secret.
- Only admin-approved users may authorize: assign the permission set
  **PMIMP API Access** (the seeded workspace owner has it).
- Callback URLs: `https://oauth.pstmn.io/v1/callback` (Postman) and
  `http://localhost:1717/OauthRedirect` (Salesforce CLI).

To connect a client:

1. In Setup, open **External Client App Manager → PMIMP API → Settings → OAuth Settings**
   and copy the consumer key and secret (they are generated per org).
2. Postman: Authorization type **OAuth 2.0**, grant type **Authorization Code (With
   PKCE)**, auth URL `https://<my-domain>/services/oauth2/authorize`, token URL
   `https://<my-domain>/services/oauth2/token`, scope `api refresh_token`, and the key and
   secret from step 1.
3. Start with `GET /services/apexrest/v1/workspaces` to find your workspace IDs.

Errors share one JSON shape (`code`, `message`, `fields`, `details`, `correlationId`):
400 for validation and business rules, 403 `FORBIDDEN`, 404 `NOT_FOUND`, 409 `CONFLICT`,
`STATUS_IN_USE` or `CONFIRMATION_REQUIRED`, and 500 `INTERNAL_ERROR`. Send an
`X-PMIMP-Correlation-Id` header (letters, digits, `-`, `_`, up to 64) to trace a call in
the technical log.

## Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) has three jobs:

| Job                                     | When                                              | What                                                                                                                                                                   |
| --------------------------------------- | ------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Lint, format, Jest, Code Analyzer       | every push to `master`, every PR, nightly, manual | Prettier, ESLint, LWC Jest, Code Analyzer (report uploaded as an artifact)                                                                                             |
| Deploy validation + Apex tests (CI org) | every push to `master`, every PR, manual          | Check-only deploy with all local Apex tests in a dedicated Developer Edition org; nothing is saved there                                                               |
| Fresh scratch org deploy + Apex tests   | nightly (03:00 UTC), manual                       | JWT login to the Dev Hub, a one-day scratch org, deploy, Apex tests, org deleted. Skipped with a warning when the Dev Hub's daily scratch org allowance (6) is used up |

Pushes that change only Markdown or `docs/` don't run CI.

Required repository secrets:

- `SF_CI_ORG_AUTH_URL`: SFDX auth URL of the CI Developer Edition org. To set it up once:
  1. Sign up for a free Developer Edition org at
     [developer.salesforce.com/signup](https://developer.salesforce.com/signup) and use
     it only for CI.
  2. `sf org login web -a pmimp-ci-de`
  3. `sf org auth show-sfdx-auth-url -o pmimp-ci-de` and copy the `force://...` URL it
     prints (`sf org display --verbose` shows it as `[REDACTED]`).
  4. Add it as the repository secret `SF_CI_ORG_AUTH_URL`.
- `SF_CLIENT_ID` (consumer key of the Dev Hub External Client App), `SF_JWT_KEY`
  (private key matching the app's certificate) and `SF_DEVHUB_USERNAME`: used by the
  scratch org job.

## Project structure

```
force-app/main/default/
  classes/        Apex: framework, selectors, domain, services, sharing, async,
                  api (REST), controllers (LWC), invocable, tests
  triggers/       one logic-free trigger per object
  lwc/            Lightning Web Components (board, cards, modals, timeline)
  objects/  customMetadata/  permissionsets/  flows/  labels/
scripts/apex/     create-demo-users.apex, seed-data.apex, schedule-jobs.apex
config/           scratch org definition
.github/          CI workflow
```

## Roadmap

| Milestone                                       | Target      |
| ----------------------------------------------- | ----------- |
| M0 Setup — repo, scratch org, CI, seed scripts  | Dec 2026    |
| M1 Foundation — data model, workspaces, sharing | Dec 2026    |
| M2 Projects, workflows, keys, work items        | Jan 2027    |
| M3 Kanban board (**v0.1**)                      | Feb 12 2027 |
| M4 Activity log and logging                     | Feb 2027    |
| M5 REST API and automation                      | Mar 2027    |
| M6 Hardening and showcase (**MVP**)             | Mar 26 2027 |

## Design documentation

The full design — HLD/LLD, ERD, UML diagrams and architecture decision records —
is maintained alongside the code and will be published with M6. Until then, this
README is the public overview.
