@IsTest(IsParallel=true)
private class OrderEventParserTest {
    private static final String SPEC_SENT = '{"subscriptionId":"sub_a1b2c3d4e5f67890abcdef12","event":{"id":"evt_01JA7K3ZQ8M4R2N9X6P5T1W0VD","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderId":"ord_77d1e9","orderFriendlyId":"OR-261001-017-2231","accountId":"acct_8f3c2a","accountFriendlyId":"AC-260914-017-2231"}}';

    @IsTest
    static void parse_specSample_statusComesFromType() {
        OrderEventParser.Parsed parsed = OrderEventParser.parse(SPEC_SENT);

        Assert.isTrue(parsed.valid);
        Assert.areEqual('sent', parsed.status);
        Assert.areEqual('order.sent', parsed.type);
        Assert.areEqual('evt_01JA7K3ZQ8M4R2N9X6P5T1W0VD', parsed.eventId);
        Assert.areEqual('ord_77d1e9', parsed.orderId);
        Assert.areEqual('OR-261001-017-2231', parsed.orderFriendlyId);
        Assert.areEqual('acct_8f3c2a', parsed.accountId);
        Assert.areEqual('AC-260914-017-2231', parsed.accountFriendlyId);
        Assert.areEqual('sub_a1b2c3d4e5f67890abcdef12', parsed.subscriptionId);
        Assert.areEqual('1.0', parsed.version);
        Assert.areEqual(Datetime.newInstanceGmt(2026, 10, 12, 14, 3, 11), parsed.occurredAt);
        Assert.isFalse(JSON.serialize(parsed).contains('amount'));
    }

    @IsTest
    static void parse_missingEventId_invalid() {
        String body = '{"subscriptionId":"sub_missing_event","event":{"type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderId":"ord_missing_event","orderFriendlyId":"OR-1","accountId":"acct_missing_event","accountFriendlyId":"AC-1"}}';

        OrderEventParser.Parsed parsed = OrderEventParser.parse(body);

        Assert.isFalse(parsed.valid);
        Assert.areEqual('event.id', parsed.invalidField);
    }

    @IsTest
    static void parse_missingOrderId_invalid() {
        String body = '{"subscriptionId":"sub_missing_order","event":{"id":"evt_missing_order","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.0"},"data":{"orderFriendlyId":"OR-1","accountId":"acct_missing_order","accountFriendlyId":"AC-1"}}';

        OrderEventParser.Parsed parsed = OrderEventParser.parse(body);

        Assert.isFalse(parsed.valid);
        Assert.areEqual('data.orderId', parsed.invalidField);
    }

    @IsTest
    static void parse_version1Minor_accepted() {
        String body = '{"subscriptionId":"sub_version","event":{"id":"evt_version_minor","type":"order.sent","occurredAt":"2026-10-12T14:03:11Z","version":"1.1"},"data":{"orderId":"ord_version_minor","orderFriendlyId":"OR-1","accountId":"acct_version_minor","accountFriendlyId":"AC-1"}}';

        OrderEventParser.Parsed parsed = OrderEventParser.parse(body);

        Assert.isTrue(parsed.valid);
        Assert.areEqual('1.1', parsed.version);
        Assert.areEqual('sent', parsed.status);
    }

    @IsTest
    static void parse_unknownField_ignored() {
        String body = '{"extra":true,"subscriptionId":"sub_unknown","event":{"id":"evt_unknown_field","type":"order.inProgress","occurredAt":"2026-10-10T10:00:00Z","version":"1.0"},"data":{"orderId":"ord_unknown_field","orderFriendlyId":"OR-1","accountId":"acct_unknown_field","accountFriendlyId":"AC-1"}}';

        OrderEventParser.Parsed parsed = OrderEventParser.parse(body);

        Assert.isTrue(parsed.valid);
        Assert.areEqual('evt_unknown_field', parsed.eventId);
        Assert.areEqual('inProgress', parsed.status);
    }

    @IsTest
    static void parse_notJson_invalid() {
        OrderEventParser.Parsed parsed = OrderEventParser.parse('not-json');

        Assert.isFalse(parsed.valid);
    }
}
