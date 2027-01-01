namespace Intuner.TerminalGui
{
    internal static class ViewStyling
    {
        public static T WithScheme<T>(this T view, ColorScheme scheme) where T : View
        {
            if (!view.SetScheme(scheme) && !Equals(view.GetScheme(), scheme))
                throw new InvalidOperationException("The view rejected its color scheme.");
            return view;
        }
    }
}
