// Veya Health on Railway: Postgres, Redis, the API, the worker, the Alloy that sends metrics to Grafana
// Cloud, and the nightly database backup. See server/README.md › Production.
//
// Secrets (keys, tokens, the Apple .p8s) are never written here. They're set once with
// `railway variables --set` and kept by `preserve()`, so this file can be read by anyone.
//
//   railway config plan     what would change (read-only)
//   railway config apply    make it so
import { defineRailway, github, postgres, preserve, project, redis, service } from "railway/iac";

const REPO = "sidhxntt/VeyaHealth";
const BRANCH = "main";

export default defineRailway(() => {
  const db = postgres("postgres");
  const cache = redis("redis");

  // Everything the API and the worker both need. Each runs the same image with a different command.
  const backend = {
    ENV: "production",
    DATABASE_URL: db.env.DATABASE_URL,
    REDIS_URL: cache.env.REDIS_URL,

    // Sign-in. The key ids name a key; the keys themselves are in APPLE_SIGNIN_KEY and APNS_KEY.
    APPLE_BUNDLE_IDS: "in.veyastudio.veyahealth",
    APPLE_TEAM_ID: "NQ55M2U74M",
    APPLE_SIGNIN_KEY_ID: preserve(),
    APPLE_SIGNIN_KEY: preserve(),
    APNS_KEY_ID: preserve(),
    APNS_KEY: preserve(),
    GOOGLE_CLIENT_IDS: preserve(),

    JWT_SECRET: preserve(),
    ENCRYPTION_KEYS: preserve(),
    ADMIN_TOKEN: preserve(),
    METRICS_TOKEN: preserve(),

    // Care+ and document reading.
    ANTHROPIC_API_KEY: preserve(),

    // Documents in S3 (ap-south-1, no endpoint: the real thing).
    S3_BUCKET: "veyahealth-documents",
    S3_REGION: "ap-south-1",
    S3_ACCESS_KEY: preserve(),
    S3_SECRET_KEY: preserve(),

    // Logs to Grafana Cloud Loki: Railway keeps the container's output to itself, so each service pushes.
    LOKI_URL: preserve(),
    LOKI_USER: preserve(),
    LOKI_TOKEN: preserve(),
    SENTRY_DSN: preserve(),

    // Documents read at once. Railway gives the container no CPU quota to read, so it's said here.
    DOCUMENT_JOBS: "2",
  };

  const api = service("api", {
    source: github(REPO, { branch: BRANCH, rootDirectory: "server" }),
    // /health answers while the process is up; /health/ready also checks Postgres, Redis and storage, and
    // is what the uptime check watches. A deploy that can't reach the database already fails in preDeploy.
    healthcheck: "/health",
    healthcheckTimeout: 120,
    preDeploy: "alembic upgrade head",
    env: {
      ...backend,
      // Railway's edge is the only thing that talks to the API, and it comes over the private network:
      // believe its X-Forwarded-For, so the per-IP sign-in limit counts real callers.
      FORWARDED_ALLOW_IPS: preserve(),
    },
  });

  const worker = service("worker", {
    source: github(REPO, { branch: BRANCH, rootDirectory: "server" }),
    start: "arq app.worker.WorkerSettings",
    env: { ...backend, METRICS_PORT: "9464" },
  });

  // Scrapes both /metrics over the private network and sends them to Grafana Cloud, and probes the API's
  // public /health/ready every minute.
  const alloy = service("alloy", {
    source: github(REPO, { branch: BRANCH, rootDirectory: "server/ops/railway-alloy" }),
    env: {
      API_METRICS_TARGET: `${api.env.RAILWAY_PRIVATE_DOMAIN}:8000`,
      WORKER_METRICS_TARGET: `${worker.env.RAILWAY_PRIVATE_DOMAIN}:9464`,
      METRICS_TOKEN: preserve(),
      GRAFANA_CLOUD_PROMETHEUS_URL: preserve(),
      GRAFANA_CLOUD_PROMETHEUS_USER: preserve(),
      GRAFANA_CLOUD_API_KEY: preserve(),
      HEALTH_URL: preserve(),
    },
  });

  // Runs and exits. Two settings the authoring file can't carry, set on the service itself: its schedule
  // (`30 21 * * *`, 03:00 India time) and "restart: never", so a finished run isn't started again. Alloy's
  // "restart: always" is set the same way.
  const backup = service("backup", {
    source: github(REPO, { branch: BRANCH, rootDirectory: "server/ops/railway-backup" }),
    env: {
      DATABASE_URL: db.env.DATABASE_URL,
      BUCKET: "veyahealth-backups",
      S3_ENDPOINT: "https://s3.ap-south-1.amazonaws.com",
      AWS_DEFAULT_REGION: "ap-south-1",
      AWS_ACCESS_KEY_ID: preserve(),
      AWS_SECRET_ACCESS_KEY: preserve(),
      KEEP_DAYS: "30",
    },
  });

  return project("veya-health", { resources: [db, cache, api, worker, alloy, backup] });
});
