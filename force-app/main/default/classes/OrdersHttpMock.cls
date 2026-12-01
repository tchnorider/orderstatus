@IsTest
public class OrdersHttpMock implements HttpCalloutMock {
    public Integer callCount = 0;
    public List<HttpRequest> requests = new List<HttpRequest>();
    public Integer forcedStatus;
    public String retryAfter;
    public Set<String> notFoundPaths = new Set<String>();
    public Integer page1NextPage;

    private static final String ACCOUNT_8F3C2A = '{"id":"acct_8f3c2a","friendlyId":"AC-260914-017-2231","name":"Northwind Plan Sponsor LLC","status":"active","updatedAt":"2026-10-12T14:03:11Z"}';
    private static final String ORDER_77D1E9 = '{"id":"ord_77d1e9","friendlyId":"OR-261001-017-2231","accountId":"acct_8f3c2a","participantRef":"p_4411","status":"sent","amount":{"value":"1250.00","currency":"USD"},"lines":[{"id":"ol_1","type":"rollover","status":"sent","amount":{"value":"1250.00","currency":"USD"}}],"createdAt":"2026-10-01T16:20:05Z","updatedAt":"2026-10-12T14:03:11Z"}';
    private static final String ORDER_52AB10 = '{"id":"ord_52ab10","friendlyId":"OR-260922-017-1187","accountId":"acct_8f3c2a","participantRef":"p_1187","status":"cleared","amount":{"value":"300.00","currency":"USD"},"lines":[],"createdAt":"2026-09-22T09:41:27Z","updatedAt":"2026-10-09T09:41:27Z"}';
    private static final String LIST_ITEM_77 = '{"id":"ord_77d1e9","friendlyId":"OR-261001-017-2231","accountId":"acct_8f3c2a","status":"sent","amount":{"value":"1250.00","currency":"USD"},"updatedAt":"2026-10-12T14:03:11Z"}';
    private static final String LIST_ITEM_52 = '{"id":"ord_52ab10","friendlyId":"OR-260922-017-1187","accountId":"acct_8f3c2a","status":"cleared","amount":{"value":"300.00","currency":"USD"},"updatedAt":"2026-10-09T09:41:27Z"}';

    public HttpResponse respond(HttpRequest request) {
        requests.add(request);
        callCount++;
        if (forcedStatus != null) {
            HttpResponse forced = json(forcedStatus, '');
            if (forcedStatus == 429 && retryAfter != null) {
                forced.setHeader('Retry-After', retryAfter);
            }
            return forced;
        }
        String path = pathOf(request.getEndpoint());
        if (notFoundPaths.contains(path)) {
            return json(404, '{"error":"not_found"}');
        }
        if (path.startsWith('/accounts/') && path.endsWith('/orders')) {
            return accountOrders(path.removeStart('/accounts/').removeEnd('/orders'), pageOf(request.getEndpoint()));
        }
        if (path.startsWith('/accounts/')) {
            return account(path.removeStart('/accounts/'));
        }
        if (path.startsWith('/orders/')) {
            return order(path.removeStart('/orders/'));
        }
        return json(404, '{"error":"not_found"}');
    }

    private String pathOf(String endpoint) {
        String marker = '/v1';
        Integer at = endpoint.indexOf(marker);
        String rest = at >= 0
            ? endpoint.substring(at + marker.length())
            : endpoint.substring(endpoint.indexOf('/', 'callout:'.length()));
        Integer query = rest.indexOf('?');
        return query >= 0 ? rest.substring(0, query) : rest;
    }

    private Integer pageOf(String endpoint) {
        Integer at = endpoint.indexOf('page=');
        if (at < 0) {
            return 1;
        }
        String rest = endpoint.substring(at + 'page='.length());
        Integer amp = rest.indexOf('&');
        String value = amp < 0 ? rest : rest.substring(0, amp);
        return Integer.valueOf(value);
    }

    private HttpResponse account(String accountId) {
        if (accountId == 'acct_8f3c2a') {
            return json(200, ACCOUNT_8F3C2A);
        }
        return json(
            200,
            '{"id":"' +
                accountId +
                '","friendlyId":"' +
                accountId +
                '","name":"Account ' +
                accountId +
                '","status":"active","updatedAt":"2026-10-12T14:03:11Z"}'
        );
    }

    private HttpResponse order(String orderId) {
        if (orderId == 'ord_77d1e9') {
            return json(200, ORDER_77D1E9);
        }
        if (orderId == 'ord_52ab10') {
            return json(200, ORDER_52AB10);
        }
        return json(
            200,
            '{"id":"' +
                orderId +
                '","friendlyId":"' +
                orderId +
                '","accountId":"acct_8f3c2a","status":"sent","amount":{"value":"1.00","currency":"USD"},"lines":[]}'
        );
    }

    private HttpResponse accountOrders(String accountId, Integer page) {
        if (accountId == 'acct_8f3c2a') {
            if (page1NextPage == null) {
                return json(
                    200,
                    '{"items":[' + LIST_ITEM_77 + ',' + LIST_ITEM_52 + '],"page":1,"pageSize":50,"nextPage":null}'
                );
            }
            if (page == 1) {
                return json(
                    200,
                    '{"items":[' + LIST_ITEM_77 + '],"page":1,"pageSize":50,"nextPage":' + page1NextPage + '}'
                );
            }
            if (page == 2) {
                return json(200, '{"items":[' + LIST_ITEM_52 + '],"page":2,"pageSize":50,"nextPage":null}');
            }
        }
        return json(200, '{"items":[],"page":' + page + ',"pageSize":50,"nextPage":null}');
    }

    private HttpResponse json(Integer status, String body) {
        HttpResponse response = new HttpResponse();
        response.setStatusCode(status);
        response.setHeader('Content-Type', 'application/json');
        response.setBody(body);
        return response;
    }
}
