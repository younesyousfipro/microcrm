// Docs:
//   Options      https://grafana.com/docs/k6/latest/using-k6/k6-options/reference/
//   Thresholds   https://grafana.com/docs/k6/latest/using-k6/thresholds/
//   http.batch   https://grafana.com/docs/k6/latest/javascript-api/k6-http/batch/

// Load test: imitates visitors who all use MicroCRM at the same time, to see whether it stays fast
// and how many copies of the front Kubernetes adds. Run by hand with k6, never by the pipeline.
//
// Usage:
//   docker run --rm -i grafana/k6:2.4.0 run -e BASE_URL=https://... - < scripts/load-test.js
// A short try, with 5 visitors for 30 seconds: add "--vus 5 --duration 30s" after "run".
//
// It only reads: no data is created, changed or deleted.
//
// How it ends: 0 if every threshold below is respected, 99 if one is not.

import http from 'k6/http';
import { check, sleep } from 'k6';

// Address of the application, without a "/" at the end. No default value: the person who runs the
// test chooses which environment receives the load.
const BASE_URL = __ENV.BASE_URL;
if (!BASE_URL) {
  throw new Error('BASE_URL is missing, see the usage at the top of the file');
}

export const options = {
  // Number of visitors: goes up to 50, stays there, goes back down
  stages: [
    { duration: '1m', target: 50 },
    { duration: '3m', target: 50 },
    { duration: '30s', target: 0 },
  ],

  // What we expect from the application
  thresholds: {
    http_req_failed: ['rate<0.01'],   // less than 1 % of the requests fail
    http_req_duration: ['p(95)<500'], // 95 % of the requests take less than 500 ms
  },
};

// Browsers accept compressed files, so the visitors do too
const params = { headers: { 'Accept-Encoding': 'gzip' } };

// One visit. Each visitor starts again until the end of the test.
export default function () {
  // 1. Opens the home page
  const page = http.get(`${BASE_URL}/`, params);
  const pageIsRight = check(page, {
    'home page is the Angular page': (response) => response.status === 200 && response.body.includes('<app-root'),
  });
  if (!pageIsRight) {
    sleep(1);
    return;
  }

  // 2. The browser downloads the files of Angular named in the page. Their names change with each
  //    version (main-KLUXFLDS.js), so they are read from the page.
  const files = page.body.match(/(main|polyfills|styles)-\w+\.(js|css)/g) || [];
  http.batch(files.map((file) => ['GET', `${BASE_URL}/${file}`, null, params]));

  // 3. Angular asks the API for the two lists of the home page
  const lists = http.batch([
    ['GET', `${BASE_URL}/api/persons`, null, params],
    ['GET', `${BASE_URL}/api/organizations`, null, params],
  ]);
  check(lists, {
    'API sends both lists': (responses) => responses.every((response) => response.status === 200),
  });

  // The visitor reads the page
  sleep(2);

  // 4. Opens the page of John Doe, created by the application each time it starts
  const person = http.batch([
    ['GET', `${BASE_URL}/api/persons/1`, null, params],
    ['GET', `${BASE_URL}/api/persons/1/organizations`, null, params],
  ]);
  check(person, {
    'API sends the person': (responses) => responses.every((response) => response.status === 200),
  });

  sleep(2);
}
