# Order Status — Salesforce Integration Exercise

Salesforce stores each Orders status event, then a queueable applies a forward-only status machine and reads amount, participant, and account name through the `Orders_API` named credential. `https://orders.example.test/v1` does not resolve. Tests stay in the org.

The custom-metadata secret is the published exercise fixture. A real secret is rotated outside this repo and stored in protected custom metadata.

## Deploy and test

This workspace uses org alias `dev`. Abort scheduled Apex jobs before a deploy that includes `OrderEventSweeper` or `OrderEventDrainer`.

```
sf project deploy start --target-org dev --source-dir force-app
sf apex run test --test-level RunLocalTests --result-format human --target-org dev --wait 20
```

`OrdersHttpMock` replaces outbound `Http.send`. Install it before the call:

```apex
OrdersHttpMock mock = new OrdersHttpMock();
Test.setMock(HttpCalloutMock.class, mock);
```

`callCount` counts requests. `forcedStatus` plus `retryAfter` force a 429. `notFoundPaths` forces a 404 for a path starting with `/orders/` or `/accounts/`. `page1NextPage = 2` pages the account order list. Default bodies are account `acct_8f3c2a` (Northwind Plan Sponsor LLC), `ord_77d1e9` sent at `1250.00` USD, and `ord_52ab10` cleared at `300.00` USD.

`OrderEventFixture` signs a blob and posts that same blob through `RestContext`. Anonymous Apex cannot call it. Do not call `Test.stopTest()` in `OrderEventResourceTest`.

## Demo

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

Then open account `acct_8f3c2a` in the Orders app. The drainer calls `Orders_API` after those posts. Until that host is a public mock, the related list will not show `sent` and `cleared`. `OrderEventDrainerTest.drain_sampleSequence_endState` is that check against the mock. Order lines load from `GET /orders/{id}` on the order record page, not on the account page.

## Jobs

`Order event sweeper` runs every five minutes as twelve schedules, because this org accepts only a single minute value. `Order reconcile` runs daily at 02:00 and repairs order headers from `GET /accounts/{id}/orders` through the same status machine. `Order event purge` runs daily at 03:30 and deletes `Applied` and `Ignored` inbox rows older than 90 days.
