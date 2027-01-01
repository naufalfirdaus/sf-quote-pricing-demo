# Salesforce Quote Pricing & Discount Approval

[![CI](https://github.com/naufalfirdaus/sf-quote-pricing-demo/actions/workflows/ci.yml/badge.svg)](https://github.com/naufalfirdaus/sf-quote-pricing-demo/actions/workflows/ci.yml)
![Apex](https://img.shields.io/badge/Apex-Salesforce-00A1E0?logo=salesforce&logoColor=white)
![LWC](https://img.shields.io/badge/LWC-Lightning%20Web%20Components-1798C1)
![SFDX](https://img.shields.io/badge/SFDX-source--driven-032D60)
![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)

A small, production-style Salesforce DX project that rolls opportunity line items up into a
**discount summary** and decides which **approval level** the discount needs. Tiers are
configured with Custom Metadata, so admins can change them without touching code.

## Features

- **Configurable approval tiers** via `Discount_Approval_Threshold__mdt` (e.g. up to 10% auto-approved, up to 25% Manager, above that Director).
- **Bulk-safe trigger** on `OpportunityLineItem` (logic-free trigger, handler, service) that keeps three fields on `Opportunity` in sync:
  `Total_Discount_Percent__c`, `Required_Approval_Level__c`, `Discount_Status__c`.
- **Validation**: a line discount below 0 or above 100 is rejected with a clear error message.
- **List-price weighted discount**: a big line weighs more than a small one (a simple average would mislead).
- **Re-approval**: when the weighted discount changes, an earlier decision is reset to *Pending Approval*.
- **LWC `quotePricingSummary`** for the Opportunity record page: line table, totals, approval badge, loading / empty / error states.
- Secure by default: `with sharing`, `WITH USER_MODE` in the controller, bind variables, no hardcoded IDs or thresholds.

![Quote Pricing Summary LWC on an Opportunity record page](docs/quote-pricing-summary.png)

*`quotePricingSummary` in a Developer Edition org with sample data: three line items roll up to a 12.68% weighted discount, which needs Manager approval.*

## Architecture

```mermaid
flowchart LR
    subgraph Salesforce
        OLI[OpportunityLineItem] -->|before/after DML| TRG[OpportunityLineItemTrigger]
        TRG --> HDL[OpportunityLineItemTriggerHandler]
        HDL --> SVC[QuotePricingService]
        SVC --> RES[DiscountTierResolver]
        CMDT[(Discount_Approval_Threshold__mdt)] --> SVC
        SVC -->|roll-up| OPP[Opportunity<br/>Total_Discount_Percent__c<br/>Required_Approval_Level__c<br/>Discount_Status__c]
        CTRL[QuotePricingController<br/>WITH USER_MODE] --> SVC
        LWC[quotePricingSummary LWC] -->|"@wire cacheable"| CTRL
    end
    USER((User)) --> LWC
```

| Layer | Class / component | Responsibility |
| --- | --- | --- |
| Trigger | `OpportunityLineItemTrigger` | No logic, delegates to the handler |
| Handler | `OpportunityLineItemTriggerHandler` | Routes trigger events |
| Service | `QuotePricingService` | Validation, totals, weighted discount, roll-up |
| Resolver | `DiscountTierResolver` | Pure lookup of the approval tier for a discount |
| Controller | `QuotePricingController` | Read-only `@AuraEnabled(cacheable=true)` API for the LWC |
| UI | `quotePricingSummary` | `lightning-datatable`, totals, approval badge |
| Config | `Discount_Approval_Threshold__mdt` | Approval tiers |

### Design notes

- **Recursion**: the roll-up only updates `Opportunity`; nothing on `Opportunity` touches line items, so the trigger cannot re-enter itself. A static "already ran" flag is intentionally avoided because it would skip valid recalculations in the same transaction.
- **System-maintained fields**: the roll-up is written in system mode so totals stay correct whatever the editing user's field access is. Reads for the UI use `WITH USER_MODE`.
- **Fail closed**: with no active tier configured, the opportunity gets `Not configured` and `Pending Approval` instead of silently passing.
- **Extra flag** `Requires_Approval__c` on the metadata type avoids comparing a label text such as "Auto Approved" in code.
- **Tier changes do not recalculate**: editing `Discount_Approval_Threshold__mdt` does not fire a trigger, so stored roll-ups keep the old result until the next line item change. The controller stays read-only: it recomputes from the current tiers, sets `isOutOfDate` when the stored percent or level differs, and shows an `effectiveStatus` (the status the next roll-up would store) so the badge and status never contradict each other. To recalculate, edit and save any line item of the opportunity (or re-save it through a data load); a bulk backfill would need a batch job, which is out of scope here.
- **Error handling**: errors are surfaced to the user via `addError` / `AuraHandledException`; a production org would add a logging framework.

## Project structure

```text
force-app/main/default/
  classes/        QuotePricingService, DiscountTierResolver, QuotePricingController, OpportunityLineItemTriggerHandler,
                  *Test classes and QuotePricingTestDataFactory
  triggers/       OpportunityLineItemTrigger
  lwc/            quotePricingSummary (+ __tests__ Jest)
  objects/        Discount_Approval_Threshold__mdt and Opportunity custom fields
  customMetadata/ Auto_Approved, Manager, Director tiers
  labels/         Custom labels used by the LWC
  permissionsets/ Quote_Pricing_Demo_User
.github/workflows/ci.yml   lint + Jest (no org login)
```

## Deploy to a scratch org

Prerequisites: [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli), a Dev Hub org, Node.js 22+.

```bash
sf org login web --set-default-dev-hub --alias devhub
sf org create scratch --definition-file config/project-scratch-def.json --alias quote-demo --set-default --duration-days 7
sf project deploy start --target-org quote-demo
sf org assign permset --name Quote_Pricing_Demo_User --target-org quote-demo
sf org open --target-org quote-demo
```

Then open an Opportunity, choose **Edit Page**, and drag **Quote Pricing Summary** onto the record page.
To use a Developer Edition or sandbox instead, skip the scratch org step and deploy with
`sf project deploy start --target-org <alias>`.

## Run the tests

```bash
# Apex (needs an org)
sf apex run test --target-org quote-demo --test-level RunLocalTests --result-format human --code-coverage --wait 10

# LWC Jest and lint (no org needed)
npm install
npm run lint
npm test
```

### Test notes

- Apex tests create their own data (no `SeeAllData`) and cover positive, negative, 200-record bulk and a user without access.
- Validated against a Developer Edition org (API 68.0, check-only deploy): 29/29 Apex tests passing, code coverage 98.9–100% per class.
- The tier tests read the **deployed** `Discount_Approval_Threshold__mdt` records (10 / 25 / 100 percent) instead of a test-only override. `deployedThresholdsMatchAssumption` states this precondition, so an org with different records fails with a clear message.
- The no-access test uses the standard *Minimum Access - Salesforce* profile.

## Continuous integration

`.github/workflows/ci.yml` installs dependencies, checks metadata XML, lints the LWC code and runs Jest.
It never logs in to a Salesforce org.

## License

[MIT](LICENSE) (c) 2027 Naufal Firdaus
