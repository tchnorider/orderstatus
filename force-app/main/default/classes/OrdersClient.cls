public with sharing class OrdersClient {
    private static final String PREFIX = 'callout:Orders_API';
    private static final Integer TIMEOUT_MS = 10000;

    public virtual class OrdersResult {
        public Boolean found;
        public Integer retryAfterSeconds;
    }

    public class RetryException extends Exception {
        public Integer retryAfterSeconds;
    }

    public class AccountView extends OrdersResult {
        public String id;
        public String friendlyId;
        public String name;
        public String status;
    }

    public class OrderView extends OrdersResult {
        public String id;
        public String friendlyId;
        public String accountId;
        public String participantRef;
        public String status;
        public Decimal amount;
        public String currencyCode;
        public Datetime updatedAt;
        public List<LineView> lines;
    }

    public class LineView {
        public String id;
        public String type;
        public String status;
        public Decimal amount;
        public String currencyCode;
    }

    public class OrderPage {
        public List<OrderView> items;
        public Integer nextPage;
    }

    public static AccountView getAccount(String accountId) {
        HttpResponse response = send('GET', '/accounts/' + accountId);
        if (response.getStatusCode() == 404) {
            AccountView missing = new AccountView();
            missing.found = false;
            return missing;
        }
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
        AccountView view = new AccountView();
        view.found = true;
        view.id = stringValue(body.get('id'));
        view.friendlyId = stringValue(body.get('friendlyId'));
        view.name = stringValue(body.get('name'));
        view.status = stringValue(body.get('status'));
        return view;
    }

    public static OrderView getOrder(String orderId) {
        HttpResponse response = send('GET', '/orders/' + orderId);
        if (response.getStatusCode() == 404) {
            OrderView missing = new OrderView();
            missing.found = false;
            return missing;
        }
        return parseOrder((Map<String, Object>) JSON.deserializeUntyped(response.getBody()));
    }

    public static OrderPage getAccountOrders(String accountId, Integer page, Integer pageSize) {
        HttpResponse response = send(
            'GET',
            '/accounts/' + accountId + '/orders?page=' + page + '&pageSize=' + pageSize
        );
        if (response.getStatusCode() == 404) {
            OrderPage missing = new OrderPage();
            missing.items = new List<OrderView>();
            return missing;
        }
        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(response.getBody());
        OrderPage result = new OrderPage();
        result.items = new List<OrderView>();
        Object rawItems = body.get('items');
        if (rawItems instanceof List<Object>) {
            for (Object rawItem : (List<Object>) rawItems) {
                if (rawItem instanceof Map<String, Object>) {
                    result.items.add(parseOrder((Map<String, Object>) rawItem));
                }
            }
        }
        Object nextPage = body.get('nextPage');
        if (nextPage != null) {
            result.nextPage = Integer.valueOf(String.valueOf(nextPage));
        }
        return result;
    }

    public static List<OrderView> getAllAccountOrders(String accountId) {
        List<OrderView> allItems = new List<OrderView>();
        Integer page = 1;
        while (page != null) {
            OrderPage current = getAccountOrders(accountId, page, 50);
            if (current.items != null) {
                allItems.addAll(current.items);
            }
            page = current.nextPage;
        }
        return allItems;
    }

    private static HttpResponse send(String method, String path) {
        HttpRequest request = new HttpRequest();
        request.setEndpoint(PREFIX + path);
        request.setMethod(method);
        request.setTimeout(TIMEOUT_MS);
        request.setHeader('Authorization', 'Bearer {!$Credential.Orders_API.BearerToken}');
        HttpResponse response = new Http().send(request);
        Integer status = response.getStatusCode();
        if (status == 429) {
            RetryException failure = new RetryException('retry');
            failure.retryAfterSeconds = retryAfterSeconds(response);
            throw failure;
        }
        if (status != 200 && status != 404) {
            throw new CalloutException('Orders API returned ' + status);
        }
        return response;
    }

    private static Integer retryAfterSeconds(HttpResponse response) {
        String header = response.getHeader('Retry-After');
        if (String.isBlank(header)) {
            return 60;
        }
        return Integer.valueOf(header);
    }

    private static OrderView parseOrder(Map<String, Object> body) {
        OrderView view = new OrderView();
        view.found = true;
        view.id = stringValue(body.get('id'));
        view.friendlyId = stringValue(body.get('friendlyId'));
        view.accountId = stringValue(body.get('accountId'));
        view.participantRef = stringValue(body.get('participantRef'));
        view.status = stringValue(body.get('status'));
        view.updatedAt = parseGmt(stringValue(body.get('updatedAt')));
        Object amount = body.get('amount');
        if (amount instanceof Map<String, Object>) {
            Map<String, Object> money = (Map<String, Object>) amount;
            if (money.get('value') != null) {
                view.amount = Decimal.valueOf(String.valueOf(money.get('value')));
            }
            view.currencyCode = stringValue(money.get('currency'));
        }
        view.lines = new List<LineView>();
        Object rawLines = body.get('lines');
        if (rawLines instanceof List<Object>) {
            for (Object rawLine : (List<Object>) rawLines) {
                if (rawLine instanceof Map<String, Object>) {
                    view.lines.add(parseLine((Map<String, Object>) rawLine));
                }
            }
        }
        return view;
    }

    private static LineView parseLine(Map<String, Object> body) {
        LineView line = new LineView();
        line.id = stringValue(body.get('id'));
        line.type = stringValue(body.get('type'));
        line.status = stringValue(body.get('status'));
        Object amount = body.get('amount');
        if (amount instanceof Map<String, Object>) {
            Map<String, Object> money = (Map<String, Object>) amount;
            if (money.get('value') != null) {
                line.amount = Decimal.valueOf(String.valueOf(money.get('value')));
            }
            line.currencyCode = stringValue(money.get('currency'));
        }
        return line;
    }

    private static String stringValue(Object value) {
        return value == null ? null : String.valueOf(value);
    }

    private static Datetime parseGmt(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String normalized = value.trim();
        if (normalized.endsWith('Z')) {
            normalized = normalized.substring(0, normalized.length() - 1);
        }
        normalized = normalized.replace('T', ' ');
        Integer fraction = normalized.indexOf('.');
        if (fraction > 0) {
            normalized = normalized.substring(0, fraction);
        }
        return Datetime.valueOfGmt(normalized);
    }
}
