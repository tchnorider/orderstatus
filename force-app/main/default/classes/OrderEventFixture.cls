@IsTest
public class OrderEventFixture {
    public static List<Object> sampleEvents() {
        StaticResource resource = [
            SELECT Body
            FROM StaticResource
            WHERE Name = 'orders_sample_sequence'
            LIMIT 1
        ];
        return (List<Object>) JSON.deserializeUntyped(resource.Body.toString());
    }

    public static String rawJson(Object event) {
        return JSON.serialize(event);
    }

    public static String signatureFor(Blob rawBody) {
        return OrderSignatureVerifier.sign(rawBody, Order_Settings__mdt.getInstance('Default').Secret__c);
    }

    public static void installRest(Blob rawBody, String signature) {
        RestRequest request = new RestRequest();
        request.requestUri = '/services/apexrest/orders/events';
        request.httpMethod = 'POST';
        request.requestBody = rawBody;
        request.addHeader('Orders-Signature', signature);
        RestContext.request = request;
        RestContext.response = new RestResponse();
    }

    public static RestResponse post(Blob rawBody, String signature) {
        installRest(rawBody, signature);
        OrderEventResource.post();
        return RestContext.response;
    }
}
