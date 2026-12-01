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
}
