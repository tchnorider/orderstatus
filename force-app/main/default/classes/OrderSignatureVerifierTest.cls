@IsTest(IsParallel=true)
private class OrderSignatureVerifierTest {
    private static final String SECRET = 'orders-takehome-2026';

    @IsTest
    static void verify_exactBytes_matches() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_exact","type":"order.sent"}}');
        Assert.isTrue(OrderSignatureVerifier.matches(raw, OrderSignatureVerifier.sign(raw, SECRET), SECRET));
    }

    @IsTest
    static void verify_reserializedJson_rejects() {
        String literal = '{\n  "event": {\n    "id": "evt_reserialize",\n    "type": "order.sent"\n  }\n}';
        String reserialized = JSON.serialize(JSON.deserializeUntyped(literal));
        Assert.areNotEqual(
            EncodingUtil.convertToHex(Blob.valueOf(literal)),
            EncodingUtil.convertToHex(Blob.valueOf(reserialized))
        );
        Assert.isFalse(
            OrderSignatureVerifier.matches(
                Blob.valueOf(literal),
                OrderSignatureVerifier.sign(Blob.valueOf(reserialized), SECRET),
                SECRET
            )
        );
    }

    @IsTest
    static void verify_wrongSecret_rejects() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_wrong_secret","type":"order.sent"}}');
        String header = OrderSignatureVerifier.sign(raw, 'other-secret');
        Assert.isFalse(OrderSignatureVerifier.matches(raw, header, SECRET));
    }

    @IsTest
    static void verify_oneBitFlip_rejects() {
        String original = '{"event":{"id":"evt_flip","type":"order.sent"}}';
        Blob raw = Blob.valueOf(original);
        String header = OrderSignatureVerifier.sign(raw, SECRET);
        String flipped = original.substring(0, original.length() - 1) + 'x';
        Assert.isFalse(OrderSignatureVerifier.matches(Blob.valueOf(flipped), header, SECRET));
    }

    @IsTest
    static void verify_upperHex_matches() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_upper","type":"order.sent"}}');
        String header = OrderSignatureVerifier.sign(raw, SECRET).toUpperCase();
        Assert.isTrue(OrderSignatureVerifier.matches(raw, header, SECRET));
    }

    @IsTest
    static void verify_blankHeader_rejects() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_blank","type":"order.sent"}}');
        Assert.isFalse(OrderSignatureVerifier.matches(raw, null, SECRET));
        Assert.isFalse(OrderSignatureVerifier.matches(raw, '', SECRET));
    }

    @IsTest
    static void verify_shortHeader_rejects() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_short","type":"order.sent"}}');
        String header = OrderSignatureVerifier.sign(raw, SECRET);
        String shortHeader = header.substring(0, header.length() - 1);
        Assert.isFalse(OrderSignatureVerifier.matches(raw, shortHeader, SECRET));
    }

    @IsTest
    static void matches_overlongHeader_rejects() {
        Blob raw = Blob.valueOf('{"event":{"id":"evt_overlong","type":"order.sent"}}');
        String huge = '';
        for (Integer index = 0; index < 200; index++) {
            huge += '0123456789abcdef';
        }
        String notHex = '';
        for (Integer index = 0; index < 64; index++) {
            notHex += 'z';
        }
        Assert.isFalse(OrderSignatureVerifier.matches(raw, huge, SECRET));
        Assert.isFalse(OrderSignatureVerifier.matches(raw, notHex, SECRET));
    }
}
