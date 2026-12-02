public inherited sharing class OrderSignatureVerifier {
    public static String sign(Blob rawBody, String secret) {
        return EncodingUtil.convertToHex(Crypto.generateMac('hmacSHA256', rawBody, Blob.valueOf(secret)));
    }

    public static Boolean matches(Blob rawBody, String headerHex, String secret) {
        if (String.isBlank(headerHex) || headerHex.length() != 64 || !isHex(headerHex)) {
            return false;
        }
        String expected = sign(rawBody, secret);
        String actual = headerHex.toLowerCase();
        Integer difference = 0;
        for (Integer index = 0; index < 64; index++) {
            difference |= expected.charAt(index) ^ actual.charAt(index);
        }
        return difference == 0;
    }

    private static Boolean isHex(String headerHex) {
        String actual = headerHex.toLowerCase();
        for (Integer index = 0; index < actual.length(); index++) {
            String character = actual.substring(index, index + 1);
            Boolean digit = character >= '0' && character <= '9';
            Boolean letter = character >= 'a' && character <= 'f';
            if (!digit && !letter) {
                return false;
            }
        }
        return true;
    }
}
