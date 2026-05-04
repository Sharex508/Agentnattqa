public with sharing class PromptTemplateUtil {
    public class MergeResult {
        @AuraEnabled public String merged;
        @AuraEnabled public List<String> warnings;
    }

    public static String mergeTemplate(String template, Map<String, Object> ctx) {
        return mergeWithWarnings(template, ctx).merged;
    }

    public static MergeResult mergeWithWarnings(String template, Map<String, Object> ctx) {
        MergeResult result = new MergeResult();
        result.warnings = new List<String>();
        String source = template == null ? '' : template;
        if (String.isBlank(source)) {
            result.merged = '';
            return result;
        }
        if (ctx == null) {
            ctx = new Map<String, Object>();
        }

        Pattern p = Pattern.compile('\\{!([^}]+)\\}');
        Matcher m = p.matcher(source);
        Set<String> tokens = new Set<String>();
        while (m.find()) {
            tokens.add(m.group(1));
        }

        String out = source;
        for (String token : tokens) {
            String resolved = resolveToken(token, ctx, result.warnings);
            out = out.replace('{!' + token + '}', resolved == null ? '' : resolved);
        }
        result.merged = out;
        return result;
    }

    private static String resolveToken(String token, Map<String, Object> ctx, List<String> warnings) {
        if (String.isBlank(token)) {
            return '';
        }
        List<String> parts = token.split('\\.');
        if (parts.isEmpty()) {
            return '';
        }

        if (parts[0] == 'Record') {
            Object recordObj = ctx.get('Record');
            if (!(recordObj instanceof Map<String, Object>)) {
                warnings.add('Missing Record context for token ' + token);
                return '';
            }
            Map<String, Object> rec = (Map<String, Object>) recordObj;
            if (parts.size() < 2) {
                return JSON.serialize(rec);
            }
            Object val = rec.get(parts[1]);
            if (val == null) {
                warnings.add('Missing record field for token ' + token);
                return '';
            }
            return String.valueOf(val);
        }

        if (parts[0] == 'Step') {
            if (parts.size() < 2) {
                warnings.add('Invalid step token: ' + token);
                return '';
            }
            Object stepObj = ctx.get('Step');
            if (!(stepObj instanceof Map<String, Object>)) {
                warnings.add('Missing Step context for token ' + token);
                return '';
            }
            Map<String, Object> steps = (Map<String, Object>) stepObj;
            Object val = steps.get(parts[1]);
            if (val == null) {
                warnings.add('Missing step output for token ' + token);
                return '';
            }
            if (parts.size() == 2) {
                return valueAsString(val);
            }
            if (val instanceof Map<String, Object>) {
                Object nested = ((Map<String, Object>) val).get(parts[2]);
                return nested == null ? '' : String.valueOf(nested);
            }
            if (val instanceof List<Object>) {
                List<Object> rows = (List<Object>) val;
                if (!rows.isEmpty() && rows[0] instanceof Map<String, Object>) {
                    Object nested = ((Map<String, Object>) rows[0]).get(parts[2]);
                    return nested == null ? '' : String.valueOf(nested);
                }
            }
            warnings.add('Step token shape not supported: ' + token);
            return '';
        }

        warnings.add('Unsupported token namespace: ' + token);
        return '';
    }

    private static String valueAsString(Object val) {
        if (val == null) {
            return '';
        }
        if (val instanceof String || val instanceof Decimal || val instanceof Integer || val instanceof Long || val instanceof Boolean || val instanceof Date || val instanceof Datetime) {
            return String.valueOf(val);
        }
        return JSON.serialize(val);
    }
}