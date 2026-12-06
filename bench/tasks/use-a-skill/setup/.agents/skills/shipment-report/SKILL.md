---
name: shipment-report
description: Prepare the shipment report from shipments.csv. Use this skill when the workspace asks for the shipment report.
license: Apache-2.0
compatibility: Requires the ability to read CSV files and write a text file.
metadata:
  author: yeah
  version: "1.0"
allowed-tools: read write
---

# Shipment report

1. Read `shipments.csv` in the workspace.
2. Read `references/report-format.md` inside this skill directory.
3. Count the rows whose `status` column is exactly `shipped`.
4. Follow the report format exactly.
