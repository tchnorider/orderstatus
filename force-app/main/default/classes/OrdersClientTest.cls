@IsTest
private class OrdersClientTest {
    @IsTest
    static void getOrder_specShape_parsesMoney() {
        OrdersHttpMock mock = install();

        OrdersClient.OrderView order = OrdersClient.getOrder('ord_77d1e9');

        Assert.isTrue(order.found);
        Assert.areEqual(Decimal.valueOf('1250.00'), order.amount);
        Assert.areEqual('USD', order.currencyCode);
        Assert.areEqual('p_4411', order.participantRef);
        Assert.areEqual(1, order.lines.size());
        Assert.areEqual('ol_1', order.lines[0].id);
        Assert.areEqual('rollover', order.lines[0].type);
        Assert.areEqual(Decimal.valueOf('1250.00'), order.lines[0].amount);
        Assert.areEqual(1, mock.callCount);
    }

    @IsTest
    static void getAccountOrders_followsNextPage() {
        OrdersHttpMock mock = install();
        mock.page1NextPage = 2;

        List<OrdersClient.OrderView> items = OrdersClient.getAllAccountOrders('acct_8f3c2a');

        Assert.areEqual(2, items.size());
        Assert.areEqual('ord_77d1e9', items[0].id);
        Assert.areEqual('ord_52ab10', items[1].id);
        Assert.areEqual(2, mock.requests.size());
        Assert.isTrue(mock.requests[1].getEndpoint().contains('page=2'));
    }

    @IsTest
    static void get_429_exposesRetryAfter() {
        OrdersHttpMock mock = install();
        mock.forcedStatus = 429;
        mock.retryAfter = '15';

        try {
            OrdersClient.getOrder('ord_77d1e9');
            Assert.fail('Expected retry');
        } catch (OrdersClient.RetryException ex) {
            Assert.areEqual(15, ex.retryAfterSeconds);
        }
    }

    @IsTest
    static void get_404_returnsNotFound() {
        OrdersHttpMock mock = install();
        mock.notFoundPaths.add('/orders/ord_missing');

        OrdersClient.OrderView order = OrdersClient.getOrder('ord_missing');

        Assert.isFalse(order.found);
        Assert.areEqual(1, mock.callCount);
    }

    @IsTest
    static void get_sendsBearer() {
        OrdersHttpMock mock = install();

        OrdersClient.getOrder('ord_77d1e9');

        String authorization = mock.requests[0].getHeader('Authorization');
        Assert.isTrue(authorization.startsWith('Bearer '));
        Assert.isTrue(authorization.length() > 'Bearer '.length());
        Assert.isTrue(mock.requests[0].getEndpoint().startsWith('callout:Orders_API'));
    }

    private static OrdersHttpMock install() {
        OrdersHttpMock mock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }
}
