@IsTest
private class OrderEventResourceTest {
    @IsTest
    static void post_badSignature_401() {
        OrdersHttpMock mock = installMock();
        Blob rawBody = body('evt_res_bad_sig', 'ord_res_bad_sig', 'acct_res_bad_sig');

        RestResponse response = OrderEventFixture.post(rawBody, 'deadbeef');

        Assert.areEqual(401, response.statusCode);
        Assert.areEqual('invalid_signature', errorOf(response));
        Assert.areEqual(0, [SELECT COUNT() FROM Order_Event__c]);
        Assert.areEqual(0, Limits.getPublishImmediateDML());
        Assert.areEqual(0, Limits.getCallouts());
        Assert.areEqual(0, mock.callCount);
    }

    @IsTest
    static void post_malformed_400() {
        OrdersHttpMock mock = installMock();
        Blob rawBody = Blob.valueOf('{}');

        RestResponse response = OrderEventFixture.post(rawBody, OrderEventFixture.signatureFor(rawBody));

        Assert.areEqual(400, response.statusCode);
        Map<String, Object> payload = payloadOf(response);
        Assert.areEqual('invalid_body', payload.get('error'));
        Assert.areEqual('event.id', payload.get('field'));
        Assert.areEqual(0, [SELECT COUNT() FROM Order_Event__c]);
        Assert.areEqual(0, mock.callCount);
    }

    @IsTest
    static void post_valid_200() {
        OrdersHttpMock mock = installMock();
        Blob rawBody = body('evt_res_valid', 'ord_res_valid', 'acct_res_valid');
        Integer dmlBefore = Limits.getDmlStatements();

        RestResponse response = OrderEventFixture.post(rawBody, OrderEventFixture.signatureFor(rawBody));

        Assert.areEqual(200, response.statusCode);
        Map<String, Object> payload = payloadOf(response);
        Assert.areEqual('evt_res_valid', payload.get('eventId'));
        Assert.areEqual('accepted', payload.get('disposition'));
        Order_Event__c row = [SELECT Processing_Status__c FROM Order_Event__c];
        Assert.areEqual('Received', row.Processing_Status__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c]);
        Assert.areEqual(0, Limits.getPublishImmediateDML());
        Assert.areEqual(dmlBefore + 2, Limits.getDmlStatements());
        Assert.areEqual(0, Limits.getCallouts());
        Assert.areEqual(0, mock.callCount);
    }

    @IsTest
    static void post_duplicate_200() {
        OrdersHttpMock mock = installMock();
        Blob rawBody = body('evt_res_dup', 'ord_res_dup', 'acct_res_dup');
        String signature = OrderEventFixture.signatureFor(rawBody);

        OrderEventFixture.post(rawBody, signature);
        RestResponse second = OrderEventFixture.post(rawBody, signature);

        Assert.areEqual(200, second.statusCode);
        Assert.areEqual('duplicate', payloadOf(second).get('disposition'));
        Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c]);
        Assert.areEqual('Received', [SELECT Processing_Status__c FROM Order_Event__c].Processing_Status__c);
        Assert.areEqual(0, mock.callCount);
    }

    @IsTest
    static void post_asIntegrationUser_200() {
        OrdersHttpMock mock = installMock();
        User integrationUser = integrationUser();
        Blob rawBody = body('evt_res_runas', 'ord_res_runas', 'acct_res_runas');
        String signature = OrderEventFixture.signatureFor(rawBody);

        System.runAs(integrationUser) {
            Integer dmlBefore = Limits.getDmlStatements();
            RestResponse response = OrderEventFixture.post(rawBody, signature);

            Assert.areEqual(200, response.statusCode);
            Map<String, Object> payload = payloadOf(response);
            Assert.areEqual('evt_res_runas', payload.get('eventId'));
            Assert.areEqual('accepted', payload.get('disposition'));
            Order_Event__c row = [SELECT Processing_Status__c FROM Order_Event__c];
            Assert.areEqual('Received', row.Processing_Status__c);
            Assert.areEqual(1, [SELECT COUNT() FROM Order_Event__c]);
            Assert.areEqual(0, Limits.getPublishImmediateDML());
            Assert.areEqual(dmlBefore + 2, Limits.getDmlStatements());
            Assert.areEqual(0, Limits.getCallouts());
            Assert.areEqual(0, mock.callCount);
        }
    }

    private static OrdersHttpMock installMock() {
        OrdersHttpMock mock = new OrdersHttpMock();
        Test.setMock(HttpCalloutMock.class, mock);
        return mock;
    }

    private static Blob body(String eventId, String orderId, String accountId) {
        String json = '{"subscriptionId":"sub_test","event":{"id":"' +
            eventId +
            '","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderId":"' +
            orderId +
            '","orderFriendlyId":"OR-1","accountId":"' +
            accountId +
            '","accountFriendlyId":"AC-1"}}';
        return Blob.valueOf(json);
    }

    private static Map<String, Object> payloadOf(RestResponse response) {
        return (Map<String, Object>) JSON.deserializeUntyped(response.responseBody.toString());
    }

    private static String errorOf(RestResponse response) {
        return (String) payloadOf(response).get('error');
    }

    private static User integrationUser() {
        Profile standardUser = [SELECT Id FROM Profile WHERE Name = 'Standard User' LIMIT 1];
        String unique = String.valueOf(Math.abs(Crypto.getRandomInteger()));
        User created = new User(
            Alias = 'ordint',
            Email = 'orders.integration.' + unique + '@example.test',
            EmailEncodingKey = 'UTF-8',
            LastName = 'Integration',
            LanguageLocaleKey = 'en_US',
            LocaleSidKey = 'en_US',
            ProfileId = standardUser.Id,
            TimeZoneSidKey = 'America/Los_Angeles',
            Username = 'orders.integration.' + UserInfo.getOrganizationId() + '.' + unique + '@example.test'
        );
        insert created;
        insert new PermissionSetAssignment(
            AssigneeId = created.Id,
            PermissionSetId = [SELECT Id FROM PermissionSet WHERE Name = 'Orders_Integration' LIMIT 1].Id
        );
        return created;
    }
}
