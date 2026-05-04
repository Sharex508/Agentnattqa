@IsTest
public class PromptHttpMock implements HttpCalloutMock {
    public static Integer statusCode = 200;
    public static String responseBody = '{"final_answer":"ok"}';
    public static String lastEndpoint;
    public static String lastBody;

    public static void reset() {
        statusCode = 200;
        responseBody = '{"final_answer":"ok"}';
        lastEndpoint = null;
        lastBody = null;
    }

    public HTTPResponse respond(HTTPRequest req) {
        lastEndpoint = req.getEndpoint();
        lastBody = req.getBody();
        HttpResponse res = new HttpResponse();
        res.setStatusCode(statusCode);
        res.setBody(responseBody);
        return res;
    }
}