@RestResource(urlMapping='/orders/events')
global with sharing class OrderEventResource {
    @TestVisible
    private static final Integer MAX_BODY_BYTES = 100000;

    public class UnavailableException extends Exception {
    }

    @HttpPost
    global static void post() {
        RestResponse response = RestContext.response;
        response.addHeader('Content-Type', 'application/json');
        Blob rawBody = RestContext.request.requestBody;
        if (rawBody == null) {
            rawBody = Blob.valueOf('');
        }
        if (rawBody.size() > MAX_BODY_BYTES) {
            writeJson(response, 400, new Map<String, String>{ 'error' => 'invalid_body' });
            return;
        }
        String secret = OrderSecret.hmacKey();
        if (!OrderSignatureVerifier.matches(rawBody, signatureHeader(), secret)) {
            writeJson(response, 401, new Map<String, String>{ 'error' => 'invalid_signature' });
            return;
        }

        OrderEventParser.Parsed parsed = OrderEventParser.parse(rawBody.toString());
        if (parsed.valid != true) {
            Map<String, String> body = new Map<String, String>();
            body.put('error', 'invalid_body');
            body.put('field', parsed.invalidField);
            writeJson(response, 400, body);
            return;
        }

        OrderEventInbox.InsertResult inserted;
        try {
            inserted = OrderEventInbox.insertOnce(parsed, rawBody.toString());
        } catch (Exception ex) {
            reject(response);
            return;
        }
        if (inserted.duplicate == true) {
            writeJson(
                response,
                200,
                new Map<String, String>{ 'eventId' => parsed.eventId, 'disposition' => 'duplicate' }
            );
            return;
        }
        if (inserted.recordId == null) {
            reject(response);
            return;
        }

        Database.SaveResult published = EventBus.publish(
            new Order_Event_Received__e(
                Order_External_Id__c = parsed.orderId,
                Inbox_Id__c = String.valueOf(inserted.recordId)
            )
        );
        if (!published.isSuccess()) {
            reject(response);
            return;
        }
        writeJson(
            response,
            200,
            new Map<String, String>{ 'eventId' => parsed.eventId, 'disposition' => 'accepted' }
        );
    }

    private static String signatureHeader() {
        Map<String, String> headers = RestContext.request.headers;
        if (headers == null) {
            return null;
        }
        for (String key : headers.keySet()) {
            if (key != null && key.equalsIgnoreCase('Orders-Signature')) {
                return headers.get(key);
            }
        }
        return null;
    }

    private static void reject(RestResponse response) {
        writeJson(response, 500, new Map<String, String>{ 'error' => 'unavailable' });
        throw new UnavailableException('unavailable');
    }

    private static void writeJson(RestResponse response, Integer statusCode, Map<String, String> body) {
        response.statusCode = statusCode;
        response.responseBody = Blob.valueOf(JSON.serialize(body));
    }
}
