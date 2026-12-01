# Order Status — Salesforce Integration Exercise

Inbound order events are verified, stored, and projected onto `Order__c`. Outbound reads go through the `Orders_API` named credential (`https://orders.example.test/v1`). That host does not resolve. Every automated test stays inside the org and uses the two test-only classes below. Anonymous Apex cannot call either class.

Deploy, then run the suite against the org alias you authorized. This workspace uses `dev`.

```
sf project deploy start --target-org dev --source-dir force-app
sf apex run test --test-level RunLocalTests --result-format human --target-org dev --wait 20
```

One class:

```
sf apex run test --tests OrdersClientTest --result-format human --target-org dev --wait 10
```

`RunLocalTests` covers the nine test classes in `force-app/main/default/classes/`. A deploy that touches `OrderEventSweeper` or `OrderEventDrainer` fails while the sweeper cron jobs are pending. Abort those jobs in Setup, deploy, then schedule the sweeper again.

## Testing with the mocks

`HttpCalloutMock` replaces outbound `Http.send` only. It does not call the named credential, and it does not exercise the inbound REST resource. Inbound tests set `RestContext` and call `OrderEventResource.post()` in process.

Install the outbound mock before any call that might leave the org. A test that callouts without it throws `System.CalloutException`.

```apex
OrdersHttpMock mock = new OrdersHttpMock();
Test.setMock(HttpCalloutMock.class, mock);
```

`OrdersHttpMock` records every request and returns the spec bodies for the sample account and orders.

| Knob | Effect |
|---|---|
| `callCount` | Incremented at the start of `respond`. Resource tests assert `0`. The sample drain asserts `4`: one order GET and one account GET for `ord_77d1e9` and `ord_52ab10`. The duplicate event does not add a third pair. |
| `requests` | `List<HttpRequest>` in call order. Client tests read the endpoint and the `Authorization` header. |
| `forcedStatus` | When set, every route returns this status and an empty body, before path matching. |
| `retryAfter` | Sent as `Retry-After` when `forcedStatus` is `429`. `OrdersClient.getOrder` then throws `RetryException`. |
| `notFoundPaths` | Paths that return 404 `{ "error": "not_found" }`. Entries start with `/orders/` or `/accounts/`. |
| `page1NextPage` | When `2`, page 1 of `GET /accounts/{id}/orders` returns `nextPage: 2` and only the first item. Page 2 returns the second item and `nextPage: null`. Leave it null for the spec list. |

Default 200 bodies:

- `GET /accounts/acct_8f3c2a` — Northwind Plan Sponsor LLC, friendly id `AC-260914-017-2231`
- `GET /orders/ord_77d1e9` — status `sent`, amount `1250.00` USD
- `GET /orders/ord_52ab10` — status `cleared`, amount `300.00` USD
- Any other order id — synthetic `sent` order, amount `1.00` USD, parent `acct_8f3c2a`
- Any other account id — name `Account {id}`

Paths are matched after the `/v1` marker, or after `callout:Orders_API`, so both `callout:Orders_API/orders/ord_77d1e9` and `https://orders.example.test/v1/orders/ord_77d1e9` hit the same fixture. Unknown paths return 404.

Examples already in the suite:

```apex
mock.forcedStatus = 429;
mock.retryAfter = '15';

mock.notFoundPaths.add('/orders/ord_missing');

mock.page1NextPage = 2;
```

Sign the exact blob you post. `OrderEventFixture` builds `RestContext`, calls `post()`, and returns the response. Read `statusCode` and `responseBody`.

```apex
String json = '{"subscriptionId":"sub_test","event":{"id":"evt_test_1","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderId":"ord_test_1","orderFriendlyId":"OR-1","accountId":"acct_test_1","accountFriendlyId":"AC-1"}}';
Blob raw = Blob.valueOf(json);
RestResponse response = OrderEventFixture.post(raw, OrderEventFixture.signatureFor(raw));
```

`post_badSignature_401` posts that same blob with signature `deadbeef`. `post_duplicate_200` posts the same blob and the same signature twice. `post_malformed_400` signs `{}` so the parser fails with 400. Do not call `Test.stopTest()` in `OrderEventResourceTest`. Stopping the test delivers `Order_Event_Received__e` and runs the drainer.

The five-event sample lives in the static resource `orders_sample_sequence`. Load it through the fixture, serialize each element, and post that same string:

```apex
OrdersHttpMock mock = new OrdersHttpMock();
Test.setMock(HttpCalloutMock.class, mock);
Test.startTest();
for (Object event : OrderEventFixture.sampleEvents()) {
    String json = OrderEventFixture.rawJson(event);
    Blob raw = Blob.valueOf(json);
    OrderEventFixture.post(raw, OrderEventFixture.signatureFor(raw));
}
Test.getEventBus().deliver();
Test.stopTest();
```

After that drain, `ord_77d1e9` is `sent` with amount `1250.00`, `ord_52ab10` is `cleared` with amount `300.00`, both parent `acct_8f3c2a`, one inbox row for `evt_001` is `Applied`, and `mock.callCount` is 4.

| Test class | Mock |
|---|---|
| `OrderSignatureVerifierTest`, `OrderStatusMachineTest`, `OrderEventParserTest` | None. Pure logic, parallel. |
| `OrderEventInboxTest`, `OrderProjectionServiceTest` | None. DML only. |
| `OrdersClientTest` | `OrdersHttpMock`. Money, paging, 429, 404, and the bearer header. |
| `OrderEventResourceTest` | Both. `OrdersHttpMock.callCount` stays 0. `OrderEventFixture` posts the body. |
| `OrderEventDrainerTest` | Both. Sample, duplicate, older event, returned, 429, 404, CRM name, and a 200-order chunk. |
| `OrderEventSweeperTest` | `OrdersHttpMock`. Stale `Received` rows drain. `Applied` rows and future retries do not. |

# Salesforce DX Project

Salesforce DX is a development approach that brings source-driven development, team collaboration, and continuous integration to the Salesforce Platform. Instead of working directly in an org through a web browser, you work with metadata as source files in a local DX project, track changes in version control, and deploy through automated processes.

This project template gets you started with the tools and structure you need to build Salesforce applications using source control, scratch orgs, and the Salesforce CLI.

## Prerequisites

Before you start, make sure you have:

- **Salesforce CLI** - Download from [developer.salesforce.com/tools/salesforcecli](https://developer.salesforce.com/tools/salesforcecli). See [Install Salesforce CLI](https://developer.salesforce.com/docs/atlas.en-us.sfdx_setup.meta/sfdx_setup/sfdx_setup_install_cli.htm) for details.
- **VS Code with Salesforce Extension Pack** - See [Installation Instructions](https://developer.salesforce.com/docs/platform/sfvscode-extensions/guide/install.html) for details. Includes the Agentforce Vibes extension.
- **A development org** - Sign up for a free Developer Edition org [here](https://developer.salesforce.com/signup).
- **Dev Hub enabled** (optional, required to create scratch orgs) - You can enable Dev Hub in your development org under Setup > Dev Hub.  See [Provide Developers Access to Salesforce DX Tools](https://developer.salesforce.com/docs/atlas.en-us.sfdx_dev.meta/sfdx_dev/sfdx_setup_dx_tools.htm).

## Project Structure

Your DX project follows this structure:

- **`force-app/main/default/`** - Your metadata source files live in this default package directory. You can configure additional package directories in the `sfdx-project.json` file.
- **`config/`** - Scratch org definitions and project settings
- **`scripts/`** - Automation scripts for common tasks
- **`sfdx-project.json`** - Project manifest that defines package directories, namespace, API version, and other project-level settings

See [Salesforce DX Project Configuration](https://developer.salesforce.com/docs/atlas.en-us.sfdx_dev.meta/sfdx_dev/sfdx_dev_ws_config.htm).

## Get Started

Ready to start developing? The [Get Started with Salesforce DX](https://developer.salesforce.com/docs/atlas.en-us.sfdx_dev.meta/sfdx_dev/sfdx_dev_get_started_dx.htm) guide walks you through your first project, from creating a scratch org to creating a simple Apex class or LWC to deploying your code to a sandbox.

## Common Salesforce CLI Commands

Here are common CLI commands that you'll use the most:

- `sf org login web`: Authorize an org
- `sf org open`: Open your org in a browser
- `sf org create scratch`: Create a scratch org
- `sf project deploy start`: Deploy metadata to your org
- `sf project retrieve start`: Retrieve metadata from your org
- `sf template generate <artifact>`: Scaffold new components, such as Apex classes and triggers, LWC components, Lightning apps, and more
- `sf apex <command>`: Run Apex tests, run anonymous Apex blocks, and view logs
- `sf data <command>`: Work with test data
- `sf alias <command>`: Manage org aliases
- `sf config <command>`: Configure CLI settings

## Use Agentforce Vibes to Build Lightning Apps

Transform your ideas into custom Lightning apps that extend CRM workflows directly in Lightning Experience. Through natural conversations with Agentforce Vibes, implement custom objects and fields, complex business logic, and dynamic UI components. See [Build a Lightning App Using Agentforce Vibes](https://developer.salesforce.com/docs/platform/einstein-for-devs/guide/lexapp-overview.html).

## Additional Resources

- [Agentforce Vibes Developer Guide](https://developer.salesforce.com/docs/platform/einstein-for-devs/guide/einstein-overview.html)
- [Salesforce CLI Installation Guide](https://developer.salesforce.com/docs/atlas.en-us.sfdx_setup.meta/sfdx_setup/sfdx_setup_intro.htm)
- [Salesforce DX Developer Guide](https://developer.salesforce.com/docs/atlas.en-us.sfdx_dev.meta/sfdx_dev/)
- [Salesforce CLI Command Reference](https://developer.salesforce.com/docs/atlas.en-us.sfdx_cli_reference.meta/sfdx_cli_reference/)
- [Salesforce CLI Plugin Development Guide](https://developer.salesforce.com/docs/platform/salesforce-cli-plugin/guide/conceptual-overview.html)
- [Salesforce VS Code Extensions Documentation](https://developer.salesforce.com/tools/vscode/)
