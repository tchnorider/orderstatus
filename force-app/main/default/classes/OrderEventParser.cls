public class OrderEventParser {
    public class Parsed {
        public Boolean valid;
        public String invalidField;
        public String eventId;
        public String type;
        public String status;
        public Datetime occurredAt;
        public String version;
        public String orderId;
        public String orderFriendlyId;
        public String accountId;
        public String accountFriendlyId;
        public String subscriptionId;
    }

    public static Parsed parse(String body) {
        Parsed parsed = new Parsed();
        parsed.valid = false;
        Object raw;
        try {
            raw = JSON.deserializeUntyped(body);
        } catch (Exception ex) {
            return parsed;
        }
        if (!(raw instanceof Map<String, Object>)) {
            return parsed;
        }
        Map<String, Object> root = (Map<String, Object>) raw;
        parsed.subscriptionId = stringValue(root.get('subscriptionId'));

        Map<String, Object> event = asMap(root.get('event'));
        Map<String, Object> data = asMap(root.get('data'));
        parsed.eventId = stringValue(event.get('id'));
        parsed.type = stringValue(event.get('type'));
        parsed.version = stringValue(event.get('version'));
        String occurredAtRaw = stringValue(event.get('occurredAt'));
        parsed.orderId = stringValue(data.get('orderId'));
        parsed.orderFriendlyId = stringValue(data.get('orderFriendlyId'));
        parsed.accountId = stringValue(data.get('accountId'));
        parsed.accountFriendlyId = stringValue(data.get('accountFriendlyId'));

        if (String.isBlank(parsed.eventId)) {
            parsed.invalidField = 'event.id';
            return parsed;
        }
        if (String.isBlank(parsed.type)) {
            parsed.invalidField = 'event.type';
            return parsed;
        }
        if (String.isBlank(occurredAtRaw)) {
            parsed.invalidField = 'event.occurredAt';
            return parsed;
        }
        if (String.isBlank(parsed.orderId)) {
            parsed.invalidField = 'data.orderId';
            return parsed;
        }
        if (String.isBlank(parsed.accountId)) {
            parsed.invalidField = 'data.accountId';
            return parsed;
        }
        if (String.isNotBlank(parsed.version) && !isAcceptedVersion(parsed.version)) {
            parsed.invalidField = 'event.version';
            return parsed;
        }
        try {
            parsed.occurredAt = parseGmt(occurredAtRaw);
        } catch (Exception ex) {
            parsed.invalidField = 'event.occurredAt';
            return parsed;
        }
        parsed.status = parsed.type.startsWith('order.') ? parsed.type.substring('order.'.length()) : parsed.type;
        parsed.valid = true;
        return parsed;
    }

    private static Map<String, Object> asMap(Object value) {
        if (value instanceof Map<String, Object>) {
            return (Map<String, Object>) value;
        }
        return new Map<String, Object>();
    }

    private static String stringValue(Object value) {
        return value == null ? null : String.valueOf(value);
    }

    private static Boolean isAcceptedVersion(String version) {
        if (version == '1') {
            return true;
        }
        if (!version.startsWith('1.') || version.length() < 3) {
            return false;
        }
        String minor = version.substring(2);
        for (Integer index = 0; index < minor.length(); index++) {
            String character = minor.substring(index, index + 1);
            if (character < '0' || character > '9') {
                return false;
            }
        }
        return true;
    }

    private static Datetime parseGmt(String value) {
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
