namespace Intuner;

public sealed class NavigationException : System.Exception
{
    public string Route { get; }

    public NavigationException(string route) : base("Menu navigation requested.")
    {
        Route = route;
    }
}
