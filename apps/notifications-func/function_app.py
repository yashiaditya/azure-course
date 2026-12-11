import datetime
import json
import logging

import azure.functions as func

app = func.FunctionApp(http_auth_level=func.AuthLevel.FUNCTION)


@app.route(route="notify", methods=["POST"])
def notify(req: func.HttpRequest) -> func.HttpResponse:
    """Accepts {"to": "...", "message": "..."}; a real version would send email/SMS/Teams."""
    try:
        body = req.get_json()
    except ValueError:
        return func.HttpResponse("JSON body required", status_code=400)
    logging.info("Notification to %s: %s", body.get("to"), body.get("message"))
    return func.HttpResponse(json.dumps({"queued": True}), mimetype="application/json", status_code=202)


@app.timer_trigger(schedule="0 */30 * * * *", arg_name="timer", run_on_startup=False)
def heartbeat(timer: func.TimerRequest) -> None:
    """Runs every 30 minutes; shows up in Application Insights traces."""
    logging.info("notifications-func heartbeat %s", datetime.datetime.utcnow().isoformat())
