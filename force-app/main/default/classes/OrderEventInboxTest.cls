@IsTest
private class OrderEventInboxTest {
    @IsTest
    static void insert_newId_received() {
        String rawBody = body('evt_inbox_new', 'ord_inbox_new', 'acct_inbox_new');
        OrderEventParser.Parsed event = OrderEventParser.parse(rawBody);
        Assert.isTrue(event.valid);

        OrderEventInbox.InsertResult result = OrderEventInbox.insertOnce(event, rawBody);

        Assert.isFalse(result.duplicate);
        Assert.areEqual('Received', result.status);
        Order_Event__c row = [
            SELECT Processing_Status__c, Raw_Body__c, Attempt_Count__c, Event_Id__c
            FROM Order_Event__c
            WHERE Id = :result.recordId
        ];
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c = 'evt_inbox_new']);
        Assert.areEqual('Received', row.Processing_Status__c);
        Assert.areEqual(rawBody, row.Raw_Body__c);
        Assert.areEqual(0, row.Attempt_Count__c);
    }

    @IsTest
    static void insert_duplicate_keepsAppliedRow() {
        String rawBody = body('evt_inbox_dup', 'ord_inbox_dup', 'acct_inbox_dup');
        OrderEventParser.Parsed event = OrderEventParser.parse(rawBody);
        OrderEventInbox.InsertResult first = OrderEventInbox.insertOnce(event, rawBody);
        Order_Event__c stored = new Order_Event__c(
            Id = first.recordId,
            Processing_Status__c = 'Applied',
            Attempt_Count__c = 2
        );
        update stored;

        OrderEventInbox.InsertResult second = OrderEventInbox.insertOnce(event, rawBody);

        Assert.isTrue(second.duplicate);
        Assert.areEqual(first.recordId, second.recordId);
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c = 'evt_inbox_dup']);
        Order_Event__c row = [
            SELECT Processing_Status__c, Attempt_Count__c, Raw_Body__c
            FROM Order_Event__c
            WHERE Event_Id__c = 'evt_inbox_dup'
        ];
        Assert.areEqual('Applied', row.Processing_Status__c);
        Assert.areEqual(2, row.Attempt_Count__c);
    }

    @IsTest
    static void insert_twoHundred_singleDml() {
        List<OrderEventParser.Parsed> events = new List<OrderEventParser.Parsed>();
        List<String> rawBodies = new List<String>();
        for (Integer index = 0; index < 200; index++) {
            String eventId = 'evt_inbox_bulk_' + String.valueOf(index).leftPad(3, '0');
            String rawBody = body(eventId, 'ord_' + eventId, 'acct_inbox_bulk');
            rawBodies.add(rawBody);
            events.add(OrderEventParser.parse(rawBody));
        }

        Test.startTest();
        OrderEventInbox.insertOnce(events, rawBodies);
        Assert.areEqual(1, Limits.getDmlStatements());
        Assert.areEqual(0, Limits.getCallouts());
        Test.stopTest();

        Assert.areEqual(200, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c LIKE 'evt_inbox_bulk_%']);
    }

    private static String body(String eventId, String orderId, String accountId) {
        return '{"subscriptionId":"sub_inbox","event":{"id":"' +
            eventId +
            '","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderId":"' +
            orderId +
            '","orderFriendlyId":"OR-1","accountId":"' +
            accountId +
            '","accountFriendlyId":"AC-1"}}';
    }
}
