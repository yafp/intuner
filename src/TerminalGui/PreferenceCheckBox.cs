namespace Intuner.TerminalGui
{
    internal sealed class PreferenceCheckBox : CheckBox
    {
        public PreferenceCheckBox(string text, bool isChecked)
        {
            Text = "  " + text;
            Value = isChecked ? CheckState.Checked : CheckState.UnChecked;
        }

        protected override void OnDrawComplete(DrawContext context)
        {
            base.OnDrawComplete(context);
            Move(0, 0);
            SetAttribute(GetAttributeForRole(HasFocus ? VisualRole.Focus : VisualRole.Normal));
            AddStr(Value == CheckState.Checked ? "[x] " : "[ ] ");
        }
    }
}
