/**
 * Child class (static helper). Cue_ScenarioDemoService aane Cue_ScenarioChildService
 * aa class ne call kare chhe, jethi "child class call" scenario cover thay.
 */
public with sharing class Cue_ScenarioHelper {

    public static String normalizeName(String name) {
        if (String.isBlank(name)) {
            return 'Unknown';
        }
        return name.trim().toUpperCase();
    }

    public static Decimal calculateDiscount(Decimal amount, String tier) {
        if (amount == null || amount <= 0) {
            return 0;
        }

        if (tier == 'Gold') {
            return amount * 0.20;
        } else if (tier == 'Silver') {
            return amount * 0.10;
        } else {
            return amount * 0.05;
        }
    }

    public static Boolean isValidEmail(String email) {
        if (String.isBlank(email)) {
            return false;
        }
        return Pattern.matches('^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$', email);
    }

    public static String bucketAmount(Decimal amount) {
        String bucket;

        if (amount == null) {
            bucket = 'NONE';
        } else if (amount < 1000) {
            bucket = 'SMALL';
        } else if (amount < 100000) {
            bucket = 'MEDIUM';
        } else {
            bucket = 'LARGE';
        }

        return bucket;
    }
}