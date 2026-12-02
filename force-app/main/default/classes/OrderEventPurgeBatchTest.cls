@IsTest
private class OrderEventPurgeBatchTest {
    @IsTest
    static void execute_deletesAppliedAndIgnoredPastCutoff() {
        insert row('evt_purge_applied', 'Applied');
        insert row('evt_purge_ignored', 'Ignored');
        insert row('evt_purge_received', 'Received');
        insert row('evt_purge_waiting', 'Waiting');
        insert row('evt_purge_failed', 'Failed');
        OrderEventPurgeBatch.cutoffOverride = Datetime.now().addMinutes(1);

        Test.startTest();
        Database.executeBatch(new OrderEventPurgeBatch(), 200);
        Test.stopTest();

        Assert.areEqual(0, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c IN ('evt_purge_applied', 'evt_purge_ignored')]);
        Assert.areEqual(3, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c IN ('evt_purge_received', 'evt_purge_waiting', 'evt_purge_failed')]);
    }

    @IsTest
    static void execute_keepsFreshApplied() {
        insert row('evt_purge_fresh', 'Applied');

        Test.startTest();
        Database.executeBatch(new OrderEventPurgeBatch(), 200);
        Test.stopTest();

        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c = 'evt_purge_fresh']);
    }

    @IsTest
    static void execute_withoutDelete_keepsRow() {
        Order_Event__c kept = row('evt_purge_nodelete', 'Applied');
        insert kept;
        User limited = standardUser();
        Boolean denied = false;

        System.runAs(limited) {
            try {
                new OrderEventPurgeBatch().execute(null, new List<Order_Event__c>{ kept });
            } catch (Exception ex) {
                denied = true;
                Assert.isFalse(ex.getMessage().contains('evt_purge_nodelete'));
            }
        }

        Assert.isTrue(denied);
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c WHERE Event_Id__c = 'evt_purge_nodelete']);
    }

    private static Order_Event__c row(String eventId, String status) {
        return new Order_Event__c(
            Event_Id__c = eventId,
            Type__c = 'order.sent',
            Occurred_At__c = Datetime.newInstanceGmt(2026, 10, 1, 0, 0, 0),
            Order_External_Id__c = 'ord_purge',
            Account_External_Id__c = 'acct_purge',
            Processing_Status__c = status,
            Attempt_Count__c = 0,
            Processed_At__c = Datetime.now()
        );
    }

    private static User standardUser() {
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(Math.abs(Crypto.getRandomInteger()));
        User created = new User(
            Alias = 'ordprg',
            Email = 'orders.purge.' + unique + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Purge',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'orders.purge.' + UserInfo.getOrganizationId() + '.' + unique + '@example.test'
        );
        insert created;
        return created;
    }
}
