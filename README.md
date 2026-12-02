# Order Status — Salesforce Integration Exercise

Salesforce stores each Orders status event, then a queueable applies a forward-only status machine and reads amount, participant, and account name from Orders. Tests never leave the org. The named credential host does not resolve.

## Org prerequisites

| Need | What to use |
|---|---|
| Org | A Developer Edition org. My Domain is already deployed. Leave multi-currency off. Amount is a number plus a 3-letter currency code. |
| CLI | Salesforce CLI v2. Check with `sf --version`. |
| Alias | This workspace uses `dev`. |
| Caller check | The signed-in Salesforce user. Do not add a Site or a Connected App. |
| Body check | HMAC of the raw body. Do not add a Remote Site Setting. |

Authorize the org:

```
sf org login web --alias dev --set-default --instance-url https://login.salesforce.com
```

Assign the integration permission set to the user who posts events:

```
sf org assign permset --name Orders_Integration --target-org dev
```

| Permission set | Who | Can | Cannot |
|---|---|---|---|
| `Orders_Integration` | Integration user. Runs ingest, the sweeper, and reconcile. | Create and edit Account order fields, `Order__c`, and `Order_Event__c`. Call `Orders_API`. | Delete inbox rows. |
| `Orders_Purge` | User who runs the nightly purge. | Read and delete `Order_Event__c`. Edit is required because Salesforce will not grant Delete without it. | Create orders or call the REST resource. |
| `Orders_Lines` | Person who opens an order. | Read the order and call Orders for its lines. | See the inbox. |

## Deploy

Stop the scheduled jobs before a deploy that includes `OrderEventSweeper`, `OrderEventDrainer`, `OrderReconcileBatch`, or `OrderEventPurgeBatch`. Schedule them again after the deploy succeeds.

```
sf project deploy start --target-org dev --source-dir force-app
```

That deploy includes the schema, the `orders_sample_sequence` static resource, the named credential, the permission sets, and the Apex.

## Post-deploy configuration

Nothing else is created in Setup for the host. There is no Remote Site Setting.

| Piece | Setting | Value |
|---|---|---|
| Named credential | Name | `Orders_API` |
| Named credential | URL | `https://orders.example.test/v1` |
| Named credential | Generate Authorization Header | Off |
| Named credential | Allow formulas in HTTP headers | On |
| External credential | Name and protocol | `Orders_API`, Custom |
| External credential | Principal | `Integration` |
| External credential | Parameter | `BearerToken`, any non-empty fixture |
| Callout header | `Authorization` | `Bearer {!$Credential.Orders_API.BearerToken}` |
| HMAC secret | Record | Custom metadata `Order_Settings.Default`, field `Secret__c` |
| HMAC secret | Who reads it | `OrderSecret.hmacKey()` |
| Wake-up user | Config | `Order_Event_Received` subscriber. Replace the username with the API Only integration user before production. |

The secret in source is the published exercise fixture. A real key is rotated outside this repo and stored in protected custom metadata. Apex cannot read an External Credential secret to compute the MAC.

Apex calls `callout:Orders_API/orders/{orderId}` and `callout:Orders_API/accounts/{accountId}`.

| Check | Pass | Fail |
|---|---|---|
| Signature | 64 hex characters over the exact posted bytes | Not a match. HTTP 401 `{ "error": "invalid_signature" }`. |
| Body size | 100,000 bytes or smaller | HTTP 400 before the MAC runs. |
| Insert or publish | Inbox row stored, or a duplicate of the same `event.id` | HTTP 500 `{ "error": "unavailable" }`. The database message is not returned. |
| User access | Object and field permissions for the running user | User mode fails closed. No inbox row is written. |

`OrderEventDrainer`, `OrderEventSweeper`, and `OrderEventWake` use `inherited sharing`. Inbox, projection, drain, reconcile, and purge queries and DML run in user mode.

## Event simulation

Run this in the Developer Console or with `sf apex run`. It posts the five events in `orders_sample_sequence`. Each body is `JSON.serialize` of one array element. That same string is signed and posted. Read the static resource before the loop. `getContent()` has to run before the inserts.

```apex
String secret = Order_Settings__mdt.getInstance('Default').Secret__c;
String raw = PageReference.forResource('orders_sample_sequence').getContent().toString();
List<Object> events = (List<Object>) JSON.deserializeUntyped(raw);
for (Object event : events) {
    String json = JSON.serialize(event);
    Blob body = Blob.valueOf(json);
    RestRequest req = new RestRequest();
    req.requestUri = '/services/apexrest/orders/events';
    req.httpMethod = 'POST';
    req.requestBody = body;
    req.addHeader('Orders-Signature', OrderSignatureVerifier.sign(body, secret));
    RestContext.request = req;
    RestContext.response = new RestResponse();
    OrderEventResource.post();
}
```

Wait a few seconds, then open account `acct_8f3c2a` in the Orders app. The drainer calls `Orders_API` after the posts. That host does not resolve, so a live run stores the events and does not fill amount or status from Orders. `OrderEventDrainerTest.drain_sampleSequence_endState` is the same path against the mock. This is the end state that test checks:

| Record | State |
|---|---|
| `ord_77d1e9` | `sent`, amount `1250.00` USD, parent `acct_8f3c2a` |
| `ord_52ab10` | `cleared`, amount `300.00` USD, parent `acct_8f3c2a` |
| `evt_001` | One inbox row, `Applied` |
| Orders callouts | 4. One order GET and one account GET for each order. The duplicate event does not add another pair. |

Post `evt_001` again with the same signed body.

| Response | Related list |
|---|---|
| HTTP 200, disposition `duplicate` | Unchanged |

Order lines load from `GET /orders/{id}` on the order record page, not on the account page. If the user cannot read the order, or Orders cannot be reached, the page shows “Orders could not be read.”

## Tests

```
sf apex run test --test-level RunLocalTests --result-format human --target-org dev --wait 20
```

`OrdersHttpMock` replaces outbound `Http.send`. Install it before any call that might leave the org:

```apex
OrdersHttpMock mock = new OrdersHttpMock();
Test.setMock(HttpCalloutMock.class, mock);
```

| Knob | Set it to | Result |
|---|---|---|
| `callCount` | Read after the call | Number of `Http.send` calls. |
| `forcedStatus` and `retryAfter` | `429` and `15` | Every route returns 429 with `Retry-After`. |
| `notFoundPaths` | `/orders/...` or `/accounts/...` | 404 `{ "error": "not_found" }`. |
| `page1NextPage` | `2` | Account order list returns page 1, then page 2. Leave null for the spec list. |

Default 200 bodies:

| Request | Body |
|---|---|
| `GET /accounts/acct_8f3c2a` | Northwind Plan Sponsor LLC, friendly id `AC-260914-017-2231` |
| `GET /orders/ord_77d1e9` | `sent`, `1250.00` USD |
| `GET /orders/ord_52ab10` | `cleared`, `300.00` USD |
| Any other order | `sent`, `1.00` USD, parent `acct_8f3c2a` |
| Any other account | Name `Account {id}` |

`OrderEventFixture` signs a blob and posts that same blob through `RestContext`. Anonymous Apex cannot call it. Do not call `Test.stopTest()` in `OrderEventResourceTest`. Doing so delivers the platform event and runs the drainer. Client requests start with `callout:Orders_API`.

User mode is enforced inside `System.runAs`:

| Test | Running user | Result |
|---|---|---|
| `post_withoutPermissionSet_denied` | Standard user, no Orders permission set | No inbox row. Body is `unavailable`. |
| `post_withoutFieldAccess_denied` | Create on `Order_Event__c`, no field access | No inbox row. Body is `unavailable`. |
| `post_oversizeBody_400` | Any | Status 400. No MAC and no inbox row. |
| `matches_overlongHeader_rejects` | None. Pure check. | A header that is not 64 hex characters does not match. |
| `getLines_withoutRead_denied` | User who cannot read `Order__c` | “Orders could not be read.” |
| `execute_withoutDelete_keepsRow` | User who cannot delete `Order_Event__c` | The inbox row remains. |
| `get_sendsBearer` | None. Mock records the request. | `Authorization` starts with `Bearer `. Endpoint starts with `callout:Orders_API`. |

## Jobs

This org accepts only a single integer in the cron minutes field, so the five-minute sweeper is twelve jobs.

| Job | When | Runs as | What it does |
|---|---|---|---|
| `Order event sweeper`, plus `Order event sweeper 5` through `Order event sweeper 55` | Every five minutes | Integration user | Drains `Received`, `Waiting`, and retryable `Failed` rows. |
| `Order reconcile` | Daily at 02:00 | Integration user | Reads `GET /accounts/{id}/orders` for accounts with inbox activity in the last week and applies the same status machine. |
| `Order event purge` | Daily at 03:30 | Purge user | Deletes `Applied` and `Ignored` inbox rows older than 90 days. Leaves `Received`, `Waiting`, and `Failed`. |
