@IsTest
private class OrderEventSweeperTest {
    @IsTest
    static void execute_drainsStaleReceived() {
        insert inbox('evt_sweep_stale', 'ord_sweep_stale', 'Received', Datetime.now().addMinutes(-5));
        installMock();

        Test.startTest();
        new OrderEventSweeper().execute(null);
        Test.stopTest();

        Assert.areNotEqual(
            'Received',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_sweep_stale'].Processing_Status__c
        );
    }

    @IsTest
    static void execute_skipsApplied() {
        insert inbox('evt_sweep_applied', 'ord_sweep_applied', 'Applied', null);
        OrdersHttpMock mock = installMock();

        Test.startTest();
        new OrderEventSweeper().execute(null);
        Test.stopTest();

        Assert.areEqual(
            'Applied',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_sweep_applied'].Processing_Status__c
        );
        for (HttpRequest request : mock.requests) {
            Assert.isFalse(request.getEndpoint().contains('ord_sweep_applied'));
        }
    }

    @IsTest
    static void execute_skipsFutureAttempt() {
        insert inbox('evt_sweep_future', 'ord_sweep_future', 'Received', Datetime.now().addHours(1));
        OrdersHttpMock mock = installMock();

        Test.startTest();
        new OrderEventSweeper().execute(null);
        Test.stopTest();

        Assert.areEqual(
            'Received',
            [SELECT Processing_Status__c FROM Order_Event__c WHERE Event_Id__c = 'evt_sweep_future'].Processing_Status__c
        );
        Assert.areEqual(0, mock.callCount);
    }

    private static Order_Event__c inbox(String eventId, String orderId, String status, Datetime nextAttempt) {
        return new Order_Event__c(
            Event_Id__c = eventId,
            Type__c = 'order.inProgress',
            Occurred_At__c = Datetime.newInstanceGmt(2026, 10, 1, 0, 0, 0),
            Order_External_Id__c = orderId,
            Account_External_Id__c = 'acct_sweep',
            Order_Friendly_Id__c = 'OR-SWEEP',
            Account_Friendly_Id__c = 'AC-SWEEP',
            Processing_Status__c = status,
            Attempt_Count__c = 0,
            Next_Attempt_At__c = nextAttempt
        );
    }

    private static OrdersHttpMock installMock() {
        OrdersHttpMock mock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }
}
