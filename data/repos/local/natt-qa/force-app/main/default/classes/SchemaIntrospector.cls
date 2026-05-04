public with sharing class SchemaIntrospector {
    public class SchemaIntrospectorException extends Exception {}

    public static List<Map<String, String>> describeObject(String apiName) {
        Schema.DescribeSObjectResult d = describe(apiName);
        List<Map<String, String>> out = new List<Map<String, String>>();
        for (String f : d.fields.getMap().keySet()) {
            Schema.DescribeFieldResult fd = d.fields.getMap().get(f).getDescribe();
            out.add(new Map<String, String>{
                'apiName' => f,
                'label' => fd.getLabel(),
                'type' => String.valueOf(fd.getType())
            });
        }
        return out;
    }

    public static void assertFieldExists(String obj, String field) {
        Schema.DescribeSObjectResult d = describe(obj);
        if (!d.fields.getMap().containsKey(field)) {
            throwMissingField(obj, field, d.fields.getMap().keySet());
        }
    }

    public static String resolveField(String obj, List<String> candidates, Boolean required) {
        Schema.DescribeSObjectResult d = describe(obj);
        Map<String, Schema.SObjectField> fields = d.fields.getMap();

        for (String c : candidates) {
            if (!String.isBlank(c) && fields.containsKey(c)) {
                return c;
            }
        }

        // Conservative fallback: normalized exact match only.
        Map<String, List<String>> normalizedToActual = new Map<String, List<String>>();
        for (String actual : fields.keySet()) {
            String norm = normalize(actual);
            if (!normalizedToActual.containsKey(norm)) {
                normalizedToActual.put(norm, new List<String>());
            }
            normalizedToActual.get(norm).add(actual);
        }

        for (String c : candidates) {
            if (String.isBlank(c)) {
                continue;
            }
            String norm = normalize(c);
            if (normalizedToActual.containsKey(norm) && normalizedToActual.get(norm).size() == 1) {
                return normalizedToActual.get(norm)[0];
            }
        }

        if (required) {
            String target = String.join(candidates, ' | ');
            throwMissingField(obj, target, fields.keySet());
        }
        return null;
    }

    private static Schema.DescribeSObjectResult describe(String apiName) {
        Map<String, Schema.SObjectType> globalDescribe = Schema.getGlobalDescribe();
        if (!globalDescribe.containsKey(apiName)) {
            throw new SchemaIntrospectorException(
                'Object not found: ' + apiName + '. Available sample: ' +
                String.join(sampleObjectNames(globalDescribe.keySet()), ', ')
            );
        }
        return globalDescribe.get(apiName).getDescribe();
    }

    private static String normalize(String value) {
        return String.isBlank(value) ? '' : value.toLowerCase().replaceAll('[^a-z0-9]', '');
    }

    private static void throwMissingField(String obj, String missing, Set<String> availableFields) {
        List<String> suggestions = suggest(missing, availableFields);
        String msg = 'Missing field on ' + obj + ': ' + missing + '.';
        if (!suggestions.isEmpty()) {
            msg += ' Suggestions: ' + String.join(suggestions, ', ');
        } else {
            msg += ' Available fields sample: ' + String.join(sampleFieldNames(availableFields), ', ');
        }
        throw new SchemaIntrospectorException(msg);
    }

    private static List<String> suggest(String target, Set<String> availableFields) {
        List<String> out = new List<String>();
        Set<String> targetTokens = tokens(target);
        for (String f : availableFields) {
            Set<String> fieldTokens = tokens(f);
            if (!targetTokens.isEmpty() && intersects(targetTokens, fieldTokens)) {
                out.add(f);
            }
        }
        out.sort();
        return truncate(out, 10);
    }

    private static Set<String> tokens(String value) {
        Set<String> out = new Set<String>();
        if (String.isBlank(value)) {
            return out;
        }
        String[] parts = value.toLowerCase().replace('__c', '').split('[^a-z0-9]+');
        for (String p : parts) {
            if (!String.isBlank(p)) {
                out.add(p);
            }
        }
        return out;
    }

    private static Boolean intersects(Set<String> a, Set<String> b) {
        for (String s : a) {
            if (b.contains(s)) {
                return true;
            }
        }
        return false;
    }

    private static List<String> sampleObjectNames(Set<String> names) {
        List<String> n = new List<String>(names);
        n.sort();
        return truncate(n, 10);
    }

    private static List<String> sampleFieldNames(Set<String> names) {
        List<String> n = new List<String>(names);
        n.sort();
        return truncate(n, 20);
    }

    private static List<String> truncate(List<String> values, Integer maxItems) {
        if (values == null) {
            return new List<String>();
        }
        if (values.size() <= maxItems) {
            return values;
        }
        List<String> out = new List<String>();
        for (Integer i = 0; i < maxItems; i++) {
            out.add(values[i]);
        }
        return out;
    }
}