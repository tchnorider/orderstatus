@IsTest
private class OrderEventDrainerTest {
    @IsTest
    static void drain_sampleSequence_endState() {
        OrdersHttpMock mock = runSample();

        assertSampleEndState();
        Assert.areEqual(4, mock.callCount);
    }

    @IsTest
    static void drain_redeliverEvt001_noChange() {
        runSample();
        RestResponse response = postRaw(sampleEvent('evt_001'));

        Assert.areEqual(200, response.statusCode);
        Assert.areEqual('duplicate', payload(response).get('disposition'));
        Assert.areEqual('sent', orderByExternalId('ord_77d1e9').Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c = 'evt_001']);
    }

    @IsTest
    static void drain_olderInProgress_ignored() {
        runSample();
        postEvent(
            'evt_older_in_progress',
            'order.inProgress',
            '2026-10-01T00:00:00Z',
            'ord_77d1e9',
            'acct_8f3c2a'
        );

        OrderEventDrainer.drain(new Set<String>{ 'ord_77d1e9' });

        Assert.areEqual('sent', orderByExternalId('ord_77d1e9').Status__c);
        Assert.areEqual(
            'Ignored',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_older_in_progress'].Processing_Status__c
        );
    }

    @IsTest
    static void drain_returnedBeforeSent_waitsThenApplies() {
        installMock();
        Test.startTest();
        postEvent('evt_ret_progress', 'order.inProgress', '2026-10-01T00:00:00Z', 'ord_return_seq', 'acct_return_seq');
        Test.getEventBus().deliver();
        Test.stopTest();
        Assert.areEqual('inProgress', orderByExternalId('ord_return_seq').Status__c);

        postEvent('evt_ret_returned', 'order.returned', '2026-10-02T00:00:00Z', 'ord_return_seq', 'acct_return_seq');
        OrderEventDrainer.drain(new Set<String>{ 'ord_return_seq' });
        Assert.areEqual(
            'Waiting',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_ret_returned'].Processing_Status__c
        );
        Assert.areEqual('inProgress', orderByExternalId('ord_return_seq').Status__c);

        postEvent('evt_ret_sent', 'order.sent', '2026-10-03T00:00:00Z', 'ord_return_seq', 'acct_return_seq');
        OrderEventDrainer.drain(new Set<String>{ 'ord_return_seq' });
        Assert.areEqual('returned', orderByExternalId('ord_return_seq').Status__c);
        Assert.areEqual(
            'Applied',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_ret_returned'].Processing_Status__c
        );
        Assert.areEqual(
            'Applied',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_ret_sent'].Processing_Status__c
        );
    }

    @IsTest
    static void drain_returnedOnNewOrder_waits() {
        installMock();
        Test.startTest();
        postEvent('evt_ret_only', 'order.returned', '2026-10-04T00:00:00Z', 'ord_return_only', 'acct_return_only');
        Test.getEventBus().deliver();
        Test.stopTest();

        Assert.areEqual(
            0,
            [SELECT COUNT() FROM Order__c WHERE Orders_Order_Id__c = 'ord_return_only' AND Status__c = 'returned']
        );
        Assert.areEqual(
            'Waiting',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_ret_only'].Processing_Status__c
        );
    }

    @IsTest
    static void drain_429_doesNotAdvanceStatus() {
        Account account = new Account(Name = 'AC-429', Orders_Account_Id__c = 'acct_429');
        insert account;
        insert new Order__c(
            Account__c = account.Id,
            Orders_Order_Id__c = 'ord_429',
            Status__c = 'inProgress',
            Enrichment_Status__c = 'Pending'
        );
        insert new Order_Event__c(
            Event_Id__c = 'evt_429_sent',
            Type__c = 'order.sent',
            Occurred_At__c = Datetime.newInstanceGmt(2026, 10, 2, 0, 0, 0),
            Order_External_Id__c = 'ord_429',
            Account_External_Id__c = 'acct_429',
            Processing_Status__c = 'Received',
            Attempt_Count__c = 0
        );
        httpMock = new OrdersHttpMock();
        httpMock.forcedStatus = 429;
        httpMock.retryAfter = '15';
        Test.setMock(HttpCalloutMock.class, httpMock);

        Test.startTest();
        System.enqueueJob(new OrderEventDrainer(new Set<String>{ 'ord_429' }));
        Test.stopTest();

        Assert.areEqual('inProgress', orderByExternalId('ord_429').Status__c);
        Order_Event__c sent = [
            SELECT Attempt_Count__c, Next_Attempt_At__c
            FROM Order_Event__c
            WHERE Event_Id__c = 'evt_429_sent'
        ];
        Assert.areEqual(1, sent.Attempt_Count__c.intValue());
        Assert.isTrue(sent.Next_Attempt_At__c > Datetime.now());
    }

    @IsTest
    static void drain_404_appliesStatusWithoutAmount() {
        OrdersHttpMock mock = installMock();
        mock.notFoundPaths.add('/orders/ord_new');
        Test.startTest();
        postEvent('evt_404', 'order.inProgress', '2026-10-01T00:00:00Z', 'ord_new', 'acct_404');
        Test.getEventBus().deliver();
        Test.stopTest();

        Order__c order = orderByExternalId('ord_new');
        Assert.areEqual('inProgress', order.Status__c);
        Assert.isNull(order.Amount__c);
        Assert.areEqual('Not_Found', order.Enrichment_Status__c);
    }

    @IsTest
    static void drain_keepsCrmAccountName() {
        insert new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_8f3c2a');
        runSample();

        Account account = [
            SELECT Name, Orders_Account_Name__c
            FROM Account
            WHERE Orders_Account_Id__c = 'acct_8f3c2a'
        ];
        Assert.areEqual('CRM Name', account.Name);
        Assert.areEqual('Northwind Plan Sponsor LLC', account.Orders_Account_Name__c);
        assertSampleEndState();
    }

    @IsTest
    static void drain_twoHundredOrders_chunksInsideLimits() {
        List<Order_Event__c> rows = new List<Order_Event__c>();
        Set<String> orderIds = new Set<String>();
        for (Integer index = 0; index < 200; index++) {
            String suffix = String.valueOf(index).leftPad(3, '0');
            String orderId = 'ord_bulk_' + suffix;
            orderIds.add(orderId);
            rows.add(
                new Order_Event__c(
                    Event_Id__c = 'evt_bulk_' + suffix,
                    Type__c = 'order.sent',
                    Occurred_At__c = Datetime.newInstanceGmt(2026, 10, 1, 0, 0, 0),
                    Order_External_Id__c = orderId,
                    Account_External_Id__c = 'acct_bulk',
                    Order_Friendly_Id__c = 'OR-' + suffix,
                    Account_Friendly_Id__c = 'AC-BULK',
                    Processing_Status__c = 'Received',
                    Attempt_Count__c = 0
                )
            );
        }
        Test.startTest();
        System.enqueueJob(new InsertBulk(rows));
        Test.stopTest();
        installMock();
        OrderEventDrainer.runChainedJobs = false;
        Set<String> remaining = OrderEventDrainer.drain(orderIds);
        Assert.areEqual(190, remaining.size());
        Assert.isTrue(Limits.getCallouts() <= 20);
        Assert.isTrue(Limits.getQueries() < 40);
        Assert.isTrue(Limits.getDmlStatements() <= 5);
        Assert.areEqual(1, Limits.getQueueableJobs());
    }

    private static OrdersHttpMock runSample() {
        OrdersHttpMock mock = installMock();
        Test.startTest();
        for (Object event : OrderEventFixture.sampleEvents()) {
            postRaw(event);
        }
        Test.getEventBus().deliver();
        Test.stopTest();
        return mock;
    }

    private static OrdersHttpMock httpMock;

    private static OrdersHttpMock installMock() {
        httpMock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, httpMock);
        return httpMock;
    }

    private static RestResponse postRaw(Object event) {
        String json = OrderEventFixture.rawJson(event);
        Blob rawBody = Blob.valueOf(json);
        return OrderEventFixture.post(rawBody, OrderEventFixture.signatureFor(rawBody));
    }

    private static Object sampleEvent(String eventId) {
        for (Object event : OrderEventFixture.sampleEvents()) {
            Map<String, Object> root = (Map<String, Object>) event;
            Map<String, Object> body = (Map<String, Object>) root.get('event');
            if (eventId == (String) body.get('id')) {
                return event;
            }
        }
        return null;
    }

    private static RestResponse postEvent(
        String eventId,
        String typeName,
        String occurredAt,
        String orderId,
        String accountId
    ) {
        String json = '{"subscriptionId":"sub_test","event":{"id":"' +
            eventId +
            '","type":"' +
            typeName +
            '","occurredAt":"' +
            occurredAt +
            '","version":"1.0"},"data":{"orderId":"' +
            orderId +
            '","orderFriendlyId":"OR-1","accountId":"' +
            accountId +
            '","accountFriendlyId":"AC-1"}}';
        Blob rawBody = Blob.valueOf(json);
        return OrderEventFixture.post(rawBody, OrderEventFixture.signatureFor(rawBody));
    }

    private static void assertSampleEndState() {
        Order__c sent = orderByExternalId('ord_77d1e9');
        Order__c cleared = orderByExternalId('ord_52ab10');
        Assert.areEqual('sent', sent.Status__c);
        Assert.areEqual(Decimal.valueOf('1250.00'), sent.Amount__c);
        Assert.areEqual('acct_8f3c2a', sent.Account__r.Orders_Account_Id__c);
        Assert.areEqual('cleared', cleared.Status__c);
        Assert.areEqual(Decimal.valueOf('300.00'), cleared.Amount__c);
        Assert.areEqual('acct_8f3c2a', cleared.Account__r.Orders_Account_Id__c);
        List<Order_Event__c> firstEvent = [
            SELECT Processing_Status__c
            FROM Order_Event__c
            WHERE Event_Id__c = 'evt_001'
        ];
        Assert.areEqual(1, firstEvent.size());
        Assert.areEqual('Applied', firstEvent[0].Processing_Status__c);
    }

    private static Order__c orderByExternalId(String orderId) {
        return [
            SELECT Status__c, Amount__c, Enrichment_Status__c, Account__r.Orders_Account_Id__c
            FROM Order__c
            WHERE Orders_Order_Id__c = :orderId
        ];
    }

    private static Map<String, Object> payload(RestResponse response) {
        return (Map<String, Object>) JSON.deserializeUntyped(response.responseBody.toString());
    }

    private class InsertBulk implements Queueable {
        private List<Order_Event__c> rows;

        InsertBulk(List<Order_Event__c> rows) {
            this.rows = rows;
        }

        public void execute(QueueableContext context) {
            insert rows;
        }
    }
}
