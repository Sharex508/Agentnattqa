public with sharing class PromptQueryService {
    private static final Integer DEFAULT_LIMIT = 200;
    private static final Set<String> ALLOWED_OPERATORS = new Set<String>{'=', '!=', '>', '>=', '<', '<=', 'LIKE', 'IN', 'NOT IN'};

    public class ConditionRow {
        public String fieldApiName;
        public String operator;
        public String valueType;
        public String value;
        public String logical;
    }

    public class SoqlBuildResult {
        public String soql;
        public List<String> warnings;
    }

    public static Object runStepQuery(String stepType, String soql, Integer maxRows) {
        String st = String.isBlank(stepType) ? 'SOQL_LIST' : stepType.trim();

        if (st == 'STATIC_JSON') {
            if (String.isBlank(soql)) {
                return new Map<String, Object>();
            }
            return JSON.deserializeUntyped(soql);
        }

        String prepared = prepareSelectOnlySoql(soql);
        Integer cap = maxRows == null || maxRows <= 0 ? DEFAULT_LIMIT : Math.min(maxRows, DEFAULT_LIMIT);

        if (st == 'SOQL_SINGLE') {
            prepared = enforceLimit(prepared, 1);
            List<SObject> rows = Database.query(prepared);
            return rows.isEmpty() ? new Map<String, Object>() : toMap(rows[0]);
        }

        prepared = enforceLimit(prepared, cap);
        List<SObject> rowsAny = Database.query(prepared);
        return toMapList(rowsAny);
    }

    public static SoqlBuildResult applyRuleConditions(String soql, List<ConditionRow> conditions, Map<String, Object> mergeCtx) {
        SoqlBuildResult out = new SoqlBuildResult();
        out.warnings = new List<String>();
        out.soql = soql;

        if (String.isBlank(soql) || conditions == null || conditions.isEmpty()) {
            return out;
        }

        String targetObject = extractTargetObject(soql);
        if (String.isBlank(targetObject)) {
            out.warnings.add('Rule conditions skipped: unable to determine FROM object in query.');
            return out;
        }

        Map<String, Schema.SObjectType> allTypes = Schema.getGlobalDescribe();
        Schema.SObjectType sobjectType = allTypes.get(targetObject);
        if (sobjectType == null) {
            out.warnings.add('Rule conditions skipped: object not found: ' + targetObject);
            return out;
        }
        Map<String, Schema.SObjectField> fields = sobjectType.getDescribe().fields.getMap();

        List<String> fragments = new List<String>();
        List<String> logicals = new List<String>();
        for (ConditionRow cond : conditions) {
            if (cond == null || String.isBlank(cond.fieldApiName) || String.isBlank(cond.operator)) {
                continue;
            }
            String fieldApi = cond.fieldApiName.trim();
            String op = cond.operator.trim().toUpperCase();
            if (!ALLOWED_OPERATORS.contains(op)) {
                out.warnings.add('Rule condition skipped: unsupported operator "' + cond.operator + '"');
                continue;
            }
            if (!fields.containsKey(fieldApi)) {
                out.warnings.add('Rule condition skipped: field not on ' + targetObject + ': ' + fieldApi);
                continue;
            }

            String resolvedValue = cond.value;
            if (!String.isBlank(cond.valueType) && cond.valueType.trim().toLowerCase() == 'token') {
                PromptTemplateUtil.MergeResult mergedValue = PromptTemplateUtil.mergeWithWarnings(resolvedValue, mergeCtx);
                out.warnings.addAll(mergedValue.warnings);
                resolvedValue = mergedValue.merged;
            }
            if (String.isBlank(resolvedValue)) {
                out.warnings.add('Rule condition skipped: empty value for field ' + fieldApi);
                continue;
            }

            Schema.DescribeFieldResult dfr = fields.get(fieldApi).getDescribe();
            String literal = formatLiteral(dfr, op, resolvedValue, out.warnings, fieldApi);
            if (String.isBlank(literal)) {
                continue;
            }
            fragments.add(fieldApi + ' ' + op + ' ' + literal);
            logicals.add(String.isBlank(cond.logical) ? 'AND' : cond.logical.trim().toUpperCase());
        }

        if (fragments.isEmpty()) {
            return out;
        }

        String clause = '';
        for (Integer i = 0; i < fragments.size(); i++) {
            if (i == 0) {
                clause += fragments[i];
            } else {
                String logical = logicals[i];
                if (logical != 'OR') {
                    logical = 'AND';
                }
                clause += ' ' + logical + ' ' + fragments[i];
            }
        }

        out.soql = injectWhereClause(soql, clause);
        return out;
    }

    private static String prepareSelectOnlySoql(String soql) {
        if (String.isBlank(soql)) {
            throw new AuraHandledException('Step query is empty.');
        }
        String q = soql.trim();
        String qLower = q.toLowerCase();
        if (!qLower.startsWith('select ')) {
            throw new AuraHandledException('Only SELECT queries are allowed.');
        }
        List<String> blocked = new List<String>{' insert ', ' update ', ' delete ', ' upsert ', ' merge ', ' undelete ', ' truncate '};
        String padded = ' ' + qLower + ' ';
        for (String keyword : blocked) {
            if (padded.contains(keyword)) {
                throw new AuraHandledException('Only SELECT queries are allowed.');
            }
        }
        return q;
    }

    private static String enforceLimit(String soql, Integer limitVal) {
        String qLower = soql.toLowerCase();
        if (qLower.contains(' limit ')) {
            return soql;
        }
        return soql + ' LIMIT ' + limitVal;
    }

    private static String extractTargetObject(String soql) {
        Pattern p = Pattern.compile('(?i)\\bfrom\\s+([A-Za-z0-9_]+)');
        Matcher m = p.matcher(soql);
        if (m.find()) {
            return m.group(1);
        }
        return null;
    }

    private static String formatLiteral(Schema.DescribeFieldResult dfr, String op, String rawValue, List<String> warnings, String fieldApi) {
        if (op == 'IN' || op == 'NOT IN') {
            List<String> pieces = rawValue.split('\\s*,\\s*');
            List<String> formatted = new List<String>();
            for (String p : pieces) {
                if (String.isBlank(p)) {
                    continue;
                }
                String single = formatSingleLiteral(dfr, p.trim(), warnings, fieldApi);
                if (!String.isBlank(single)) {
                    formatted.add(single);
                }
            }
            if (formatted.isEmpty()) {
                warnings.add('Rule condition skipped: no values in IN list for ' + fieldApi);
                return null;
            }
            return '(' + String.join(formatted, ', ') + ')';
        }
        return formatSingleLiteral(dfr, rawValue, warnings, fieldApi);
    }

    private static String formatSingleLiteral(Schema.DescribeFieldResult dfr, String rawValue, List<String> warnings, String fieldApi) {
        Schema.DisplayType t = dfr.getType();
        String v = rawValue == null ? '' : rawValue.trim();
        if (String.isBlank(v)) {
            return null;
        }

        if (t == Schema.DisplayType.Boolean) {
            String lower = v.toLowerCase();
            if (lower == 'true' || lower == 'false') {
                return lower;
            }
            warnings.add('Rule condition skipped: invalid boolean "' + v + '" for ' + fieldApi);
            return null;
        }

        if (
            t == Schema.DisplayType.Integer || t == Schema.DisplayType.Double || t == Schema.DisplayType.Currency ||
            t == Schema.DisplayType.Percent || t == Schema.DisplayType.Long
        ) {
            if (Pattern.matches('^-?[0-9]+(\\.[0-9]+)?$', v)) {
                return v;
            }
            warnings.add('Rule condition skipped: invalid numeric "' + v + '" for ' + fieldApi);
            return null;
        }

        return '\'' + String.escapeSingleQuotes(v) + '\'';
    }

    private static String injectWhereClause(String soql, String extraClause) {
        if (String.isBlank(extraClause)) {
            return soql;
        }
        String lower = soql.toLowerCase();
        Integer insertAt = soql.length();

        List<String> markers = new List<String>{' group by ', ' order by ', ' limit ', ' offset ', ' having '};
        for (String marker : markers) {
            Integer idx = lower.indexOf(marker);
            if (idx >= 0 && idx < insertAt) {
                insertAt = idx;
            }
        }

        String head = soql.substring(0, insertAt);
        String tail = soql.substring(insertAt);
        if (head.toLowerCase().contains(' where ')) {
            return head + ' AND (' + extraClause + ')' + tail;
        }
        return head + ' WHERE (' + extraClause + ')' + tail;
    }

    public static Map<String, Object> toMap(SObject row) {
        if (row == null) {
            return new Map<String, Object>();
        }
        // getPopulatedFieldsAsMap() can return a read-only map; copy before editing.
        Map<String, Object> raw = row.getPopulatedFieldsAsMap();
        Map<String, Object> m = new Map<String, Object>();
        if (raw != null) {
            m.putAll(raw);
        }
        if (m.containsKey('attributes')) {
            m.remove('attributes');
        }
        return m;
    }

    public static List<Map<String, Object>> toMapList(List<SObject> rows) {
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        if (rows == null) {
            return out;
        }
        for (SObject row : rows) {
            out.add(toMap(row));
        }
        return out;
    }
}