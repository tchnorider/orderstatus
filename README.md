# Order Status — Salesforce Integration Exercise

Salesforce stores each Orders status event, then a queueable applies a forward-only status machine and reads amount, participant, and account name through the `Orders_API` named credential. `https://orders.example.test/v1` does not resolve. Tests stay in the org.

## Org prerequisites

- A Developer Edition org with My Domain already deployed. Leave multi-currency off. Amount is a number plus a 3-letter currency code.
- Salesforce CLI v2 (`sf --version`).
- Authorize the org. This workspace uses alias `dev`:

```
sf org login web --alias dev --set-default --instance-url https://login.salesforce.com
```

- Do not create a Site, a Remote Site Setting, or a Connected App. OAuth on the Apex REST class checks the caller. The HMAC checks the body.
- Assign `Orders_Integration` to the integration user. `Orders_Purge` is for the user who deletes old inbox rows. `Orders_Lines` is for people who open order lines.

```
sf org assign permset --name Orders_Integration --target-org dev
```

## Deploy

Abort the sweeper, reconcile, and purge schedules before a deploy that includes those classes, then schedule them again.

```
sf project deploy start --target-org dev --source-dir force-app
```

The source includes the schema, `orders_sample_sequence`, the named credential, the permission sets, and the Apex.

## Post-deploy configuration

No Remote Site Setting. Callouts use named credential `Orders_API`.

| Piece | Value |
|---|---|
| Named credential | `Orders_API`, URL `https://orders.example.test/v1` |
| External credential | `Orders_API`, protocol Custom, principal `Integration` |
| Bearer | Principal parameter `BearerToken`. Header `Authorization` = `Bearer {!$Credential.Orders_API.BearerToken}`. Generate Authorization Header is off. Allow formulas in HTTP headers is on. |
| HMAC secret | Custom metadata `Order_Settings.Default`, field `Secret__c`. Production Apex reads it only through `OrderSecret.hmacKey()`. The value in source is the published exercise fixture. A real key is rotated outside this repo and stored in protected custom metadata. Apex cannot read an External Credential secret to compute the MAC. |
| Wake-up user | `Order_Event_Received` runs the platform-event trigger as the username in that subscriber config. Replace it with the API Only integration user before production. |

`Orders_Integration` is ingest and reconcile: create and edit, no delete. `Orders_Purge` deletes `Applied` and `Ignored` rows. Salesforce requires Edit on `Order_Event__c` before it will grant Delete. `Orders_Lines` can read an order and call Orders, and cannot see the inbox.

Inbox, projection, drain, reconcile, and purge queries and DML run in user mode. `OrderEventDrainer`, `OrderEventSweeper`, and `OrderEventWake` are `inherited sharing`. A failed insert or publish returns HTTP 500 `{ "error": "unavailable" }` and does not include the database message. A body over 100,000 bytes is rejected before the MAC. A signature that is not 64 hex characters does not match.

## Event simulation

Run this in the Developer Console or with `sf apex run`. It posts the five `orders_sample_sequence` events. Each body is `JSON.serialize` of one array element, signed, and posted as that same string. `getContent()` runs before the inserts.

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

Wait a few seconds, then open account `acct_8f3c2a` in the Orders app. The drainer calls `Orders_API` after those posts. Until that host is a public mock, the related list will not show `sent` and `cleared`. `OrderEventDrainerTest.drain_sampleSequence_endState` is that check against the mock. Order lines load from `GET /orders/{id}` on the order record page. The page shows “Orders could not be read.” when the user cannot read the order or Orders cannot be reached.

Post `evt_001` again with the same signed body. The disposition is `duplicate` and the related list does not change.

## Tests

```
sf apex run test --test-level RunLocalTests --result-format human --target-org dev --wait 20
```

`OrdersHttpMock` replaces outbound `Http.send`. Install it before the call:

```apex
OrdersHttpMock mock = new OrdersHttpMock();
Test.setMock(HttpCalloutMock.class, mock);
```

`callCount` counts requests. `forcedStatus` plus `retryAfter` force a 429. `notFoundPaths` forces a 404 for a path starting with `/orders/` or `/accounts/`. `page1NextPage = 2` pages the account order list. Default bodies are account `acct_8f3c2a` (Northwind Plan Sponsor LLC), `ord_77d1e9` sent at `1250.00` USD, and `ord_52ab10` cleared at `300.00` USD.

`OrderEventFixture` signs a blob and posts that same blob through `RestContext`. Anonymous Apex cannot call it. Do not call `Test.stopTest()` in `OrderEventResourceTest`. `OrdersClient` requests start with `callout:Orders_API`.

User mode is enforced inside `System.runAs`. These tests lock that:

| Test | Result |
|---|---|
| `post_withoutPermissionSet_denied` | Standard user with no Orders permission set. No inbox row. Body is `unavailable`. |
| `post_withoutFieldAccess_denied` | Create on `Order_Event__c` without field access. Same `unavailable` result. |
| `post_oversizeBody_400` | Body over 100,000 bytes. Status 400. No MAC and no inbox row. |
| `matches_overlongHeader_rejects` | A header that is not 64 hex characters does not match. |
| `getLines_withoutRead_denied` | User who cannot read `Order__c` gets “Orders could not be read.” |
| `execute_withoutDelete_keepsRow` | Purge without delete leaves the inbox row. |
| `get_sendsBearer` | Authorization starts with `Bearer ` and the endpoint stays on the named credential. |

## Jobs

`Order event sweeper` runs every five minutes as twelve schedules, because this org accepts only a single minute value. `Order reconcile` runs daily at 02:00 and repairs order headers from `GET /accounts/{id}/orders` through the same status machine. `Order event purge` runs daily at 03:30 and deletes `Applied` and `Ignored` inbox rows older than 90 days. Schedule the sweeper and reconcile as the integration user, and the purge as the purge user.
