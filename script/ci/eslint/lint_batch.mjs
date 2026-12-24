// One ESLint process for every canary case (TS-07). Spawning the CLI per case
// starts a fresh TypeScript project for each fixture; the lint job's budget
// cannot hold that as the canary table grows. The Ruby canary feeds this
// script the case list and checks each result against its expected rules.
import { readFileSync } from "node:fs";

import { ESLint } from "eslint";

const jobs = JSON.parse(readFileSync(0, "utf8"));
const eslint = new ESLint({ cwd: process.cwd(), warnIgnored: false });
const results = [];

for (const job of jobs) {
  const [result] = await eslint.lintText(readFileSync(job.source, "utf8"), {
    filePath: job.path,
    warnIgnored: false,
  });
  results.push({
    messages: result.messages.map((message) => ({
      ruleId: message.ruleId,
      severity: message.severity,
      line: message.line,
      messageId: message.messageId,
    })),
  });
}

process.stdout.write(JSON.stringify(results));
