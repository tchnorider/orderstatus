public class OrderSignatureVerifier {
    public static String sign(Blob rawBody, String secret) {
        return EncodingUtil.convertToHex(Crypto.generateMac('hmacSHA256', rawBody, Blob.valueOf(secret)));
    }

    public static Boolean matches(Blob rawBody, String headerHex, String secret) {
        if (String.isBlank(headerHex)) {
            return false;
        }
        String expected = sign(rawBody, secret);
        String actual = headerHex.toLowerCase();
        Integer expectedLength = expected.length();
        Integer actualLength = actual.length();
        Integer limitLength = Math.max(expectedLength, actualLength);
        Integer difference = expectedLength == actualLength ? 0 : 1;
        for (Integer index = 0; index < limitLength; index++) {
            Integer expectedChar = index < expectedLength ? expected.charAt(index) : 0;
            Integer actualChar = index < actualLength ? actual.charAt(index) : 0;
            difference |= expectedChar ^ actualChar;
        }
        return difference == 0;
    }
}
