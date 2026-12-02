@IsTest
private class OrderLinesControllerTest {
    @IsTest
    static void getLines_returnsSpecLine() {
        Test.startTest();
        System.enqueueJob(new Seed('acct_lines', 'ord_77d1e9', 'Complete'));
        Test.stopTest();
        Id orderId = [SELECT Id FROM Order__c WHERE Orders_Order_Id__c = 'ord_77d1e9'].Id;
        installMock();

        List<OrderLinesController.Line> lines = OrderLinesController.getLines(orderId);

        Assert.areEqual(1, lines.size());
        Assert.areEqual('ol_1', lines[0].id);
        Assert.areEqual('rollover', lines[0].lineType);
        Assert.areEqual('sent', lines[0].status);
        Assert.areEqual(Decimal.valueOf('1250.00'), lines[0].amount);
        Assert.areEqual('USD', lines[0].currencyCode);
    }

    @IsTest
    static void getLines_notFound_returnsEmpty() {
        Test.startTest();
        System.enqueueJob(new Seed('acct_lines_missing', 'ord_missing_lines', 'Not_Found'));
        Test.stopTest();
        Id orderId = [SELECT Id FROM Order__c WHERE Orders_Order_Id__c = 'ord_missing_lines'].Id;
        OrdersHttpMock mock = installMock();
        mock.notFoundPaths.add('/orders/ord_missing_lines');

        Assert.areEqual(0, OrderLinesController.getLines(orderId).size());
    }

    @IsTest
    static void getLines_withoutRead_denied() {
        Account account = new Account(Name = 'CRM Name', Orders_Account_Id__c = 'acct_lines_deny');
        insert account;
        Order__c order = new Order__c(
            Account__c = account.Id,
            Orders_Order_Id__c = 'ord_lines_deny',
            Status__c = 'sent',
            Enrichment_Status__c = 'Complete'
        );
        insert order;
        User limited = standardUser('orders.lines.deny.');

        System.runAs(limited) {
            try {
                OrderLinesController.getLines(order.Id);
                Assert.fail('Expected denial');
            } catch (AuraHandledException ex) {
                Assert.areEqual('Orders could not be read.', ex.getMessage());
            }
        }
    }

    private class Seed implements Queueable {
        private String accountExternalId;
        private String orderExternalId;
        private String enrichment;

        Seed(String accountExternalId, String orderExternalId, String enrichment) {
            this.accountExternalId = accountExternalId;
            this.orderExternalId = orderExternalId;
            this.enrichment = enrichment;
        }

        public void execute(QueueableContext context) {
            Account account = new Account(Name = 'CRM Name', Orders_Account_Id__c = accountExternalId);
            insert account;
            insert new Order__c(
                Account__c = account.Id,
                Orders_Order_Id__c = orderExternalId,
                Status__c = 'sent',
                Enrichment_Status__c = enrichment
            );
        }
    }

    private static OrdersHttpMock installMock() {
        OrdersHttpMock mock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }

    private static User standardUser(String usernamePrefix) {
        Profile standardProfile = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(Math.abs(Crypto.getRandomInteger()));
        User created = new User(
            Alias = 'ordlin',
            Email = usernamePrefix + unique + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Lines',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardProfile.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = usernamePrefix + UserInfo.getOrganizationId() + '.' + unique + '@example.test'
        );
        insert created;
        return created;
    }
}
