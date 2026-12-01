@IsTest
private class OrderReconcileBatchTest {
    @IsTest
    static void execute_appliesForwardAndCreatesMissing() {
        insert new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_8f3c2a');
        insert order('ord_77d1e9', 'inProgress');
        insert inbox('evt_reconcile_forward');
        installMock();

        Test.startTest();
        Database.executeBatch(new OrderReconcileBatch(), 1);
        Test.stopTest();

        Order__c sent = orderById('ord_77d1e9');
        Order__c cleared = orderById('ord_52ab10');
        Assert.areEqual('sent', sent.Status__c);
        Assert.areEqual(Decimal.valueOf('1250.00'), sent.Amount__c);
        Assert.areEqual('cleared', cleared.Status__c);
        Assert.areEqual(Decimal.valueOf('300.00'), cleared.Amount__c);
        Assert.areEqual(
            'CRM Name',
            [SELECT Name FROM Account WHERE Orders_Account_Id__c = 'acct_8f3c2a'].Name
        );
    }

    @IsTest
    static void execute_ignoresBackward() {
        insert new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_8f3c2a');
        insert order('ord_77d1e9', 'cleared');
        insert inbox('evt_reconcile_back');
        installMock();

        Test.startTest();
        Database.executeBatch(new OrderReconcileBatch(), 1);
        Test.stopTest();

        Assert.areEqual('cleared', orderById('ord_77d1e9').Status__c);
    }

    @IsTest
    static void execute_skipsAccountWithoutRecentInbox() {
        insert new Account(Name = 'Quiet', Orders_Account_Id__c = 'acct_quiet');
        Id accountId = [SELECT Id FROM Account WHERE Orders_Account_Id__c = 'acct_quiet'].Id;
        insert new Order__c(
            Account__c = accountId,
            Orders_Order_Id__c = 'ord_quiet',
            Status__c = 'inProgress',
            Enrichment_Status__c = 'Pending'
        );
        OrdersHttpMock mock = installMock();

        Test.startTest();
        Database.executeBatch(new OrderReconcileBatch(), 1);
        Test.stopTest();

        Assert.areEqual('inProgress', orderById('ord_quiet').Status__c);
        Assert.areEqual(0, mock.callCount);
    }

    @IsTest
    static void execute_429_leavesOrders() {
        insert new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_8f3c2a');
        insert order('ord_77d1e9', 'inProgress');
        insert inbox('evt_reconcile_429');
        OrdersHttpMock mock = installMock();
        mock.forcedStatus = 429;
        mock.retryAfter = '15';

        Test.startTest();
        Database.executeBatch(new OrderReconcileBatch(), 1);
        Test.stopTest();

        Assert.areEqual('inProgress', orderById('ord_77d1e9').Status__c);
    }

    private static Order__c order(String orderId, String status) {
        return new Order__c(
            Account__c = [SELECT Id FROM Account WHERE Orders_Account_Id__c = 'acct_8f3c2a'].Id,
            Orders_Order_Id__c = orderId,
            Status__c = status,
            Enrichment_Status__c = 'Pending'
        );
    }

    private static Order_Event__c inbox(String eventId) {
        return new Order_Event__c(
            Event_Id__c = eventId,
            Type__c = 'order.sent',
            Occurred_At__c = Datetime.newInstanceGmt(2026, 10, 12, 0, 0, 0),
            Order_External_Id__c = 'ord_77d1e9',
            Account_External_Id__c = 'acct_8f3c2a',
            Processing_Status__c = 'Applied',
            Attempt_Count__c = 0,
            Processed_At__c = Datetime.now()
        );
    }

    private static Order__c orderById(String orderId) {
        return [
            SELECT Status__c, Amount__c
            FROM Order__c
            WHERE Orders_Order_Id__c = :orderId
        ];
    }

    private static OrdersHttpMock installMock() {
        OrdersHttpMock mock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }
}
