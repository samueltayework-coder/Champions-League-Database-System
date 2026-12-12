using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace ChampionsLeague.Controllers;

[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method)]
public class AdminAuthorizeAttribute : ActionFilterAttribute
{
    public const string SessionKey = "IsAdminAuthenticated";

    public override void OnActionExecuting(ActionExecutingContext context)
    {
        var action = context.RouteData.Values["action"]?.ToString();
        if (string.Equals(action, "Login", StringComparison.OrdinalIgnoreCase))
        {
            base.OnActionExecuting(context);
            return;
        }

        var isAuth = context.HttpContext.Session.GetString(SessionKey) == "true";
        if (!isAuth)
        {
            var returnUrl = context.HttpContext.Request.Path + context.HttpContext.Request.QueryString;
            context.Result = new RedirectToActionResult("Login", "Admin", new { returnUrl });
        }
        base.OnActionExecuting(context);
    }
}
