sealed class Wheel : Control
{
    readonly Bitmap disc;
    readonly Action<int, int> change;
    public int Hue, Sat;
    public static Color Swatch(int hue, int sat)
    {
        double h = hue / 60.0;
        int Channel(int n) => 255 - (int)Math.Round(2.55 * sat * Math.Clamp(Math.Min((n + h) % 6, 4 - (n + h) % 6), 0, 1));
        return Color.FromArgb(Channel(5), Channel(3), Channel(1));
    }
    public Wheel(int size, int hue, int sat, Action<int, int> change)
    {
        this.change = change;
        Hue = hue; Sat = sat;
        DoubleBuffered = true;
        Width = Height = size;
        disc = new Bitmap(size, size);
        for (int y = 0; y < size; y++) for (int x = 0; x < size; x++)
            {
                var (h, s) = PointColor(x, y);
                if (s <= 100) disc.SetPixel(x, y, Swatch(h, s));
            }
    }
    (int, int) PointColor(int x, int y)
    {
        int r = Width / 2 - 6;
        x -= Width / 2; y = Height / 2 - y;
        return ((int)Math.Round((Math.Atan2(y, x) * 180 / Math.PI + 360) % 360), (int)Math.Round(Math.Sqrt(x * x + y * y) * 100 / r));
    }
    protected override void OnMouseDown(MouseEventArgs e) => OnMouseMove(e);
    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (e.Button != MouseButtons.Left) return;
        (Hue, Sat) = PointColor(e.X, e.Y); Sat = Math.Min(100, Sat);
        change(Hue, Sat); Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.DrawImageUnscaled(disc, 0, 0);
        double a = Hue * Math.PI / 180, r = (Width / 2 - 6) * Sat / 100.0;
        int x = Width / 2 + (int)(r * Math.Cos(a)), y = Height / 2 - (int)(r * Math.Sin(a));
        e.Graphics.DrawEllipse(Pens.Black, x - 5, y - 5, 10, 10);
        e.Graphics.DrawEllipse(Pens.White, x - 4, y - 4, 8, 8);
    }
    protected override void Dispose(bool disposing) { if (disposing) disc.Dispose(); base.Dispose(disposing); }
}
