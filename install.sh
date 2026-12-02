#!/usr/bin/env bash
# opencam installer — no sudo, idempotent, safe to re-run.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

python_import_check() {
  "$1" -c "import PyQt6.QtWidgets, cv2, numpy" >/dev/null 2>&1
}

echo "[1/8] Choosing Python interpreter..."
PYTHON_PATH=""
if [ -f ./.python-path ]; then
  PYTHON_PATH="$(cat ./.python-path)"
  python_import_check "$PYTHON_PATH" || { rm -f ./.python-path; PYTHON_PATH=""; }
fi
if [ -z "$PYTHON_PATH" ]; then
  if [ -x ./venv/bin/python ] && python_import_check ./venv/bin/python; then
    PYTHON_PATH="./venv/bin/python"
  elif command -v python3 >/dev/null 2>&1 && python_import_check python3; then
    PYTHON_PATH="python3"
  else
    echo "[1/8] No working interpreter found — creating venv..."
    rm -rf venv
    python3 -m venv --system-site-packages venv
    ./venv/bin/pip install --quiet -r requirements.txt
    python_import_check ./venv/bin/python || {
      echo "ERROR: dependencies unavailable. Install PyQt6, OpenCV and NumPy" >&2
      echo "(Arch: python-pyqt6 python-opencv python-numpy), then re-run ./install.sh" >&2
      exit 1
    }
    PYTHON_PATH="./venv/bin/python"
  fi
fi
echo "$PYTHON_PATH" > ./.python-path

echo "[2/8] Ensuring executable permissions..."
chmod +x run.sh app.py cpp/build.sh install.sh

echo "[3/8] Installing PyGObject (for Aravis GenICam bindings)..."
# PyGObject provides the Python GI bindings used by Aravis for GigE camera support.
# The venv may not have it; install it so GigE mode works if aravis is present.
if ! "$PYTHON_PATH" -c "import gi" 2>/dev/null; then
  "$PYTHON_PATH" -m pip install --quiet PyGObject || true
fi

echo "[4/8] Generating desktop entry..."
mkdir -p ~/.local/share/applications
sed "s|@INSTALL_DIR@|$SCRIPT_DIR|" < opencam.desktop.template \
  > ~/.local/share/applications/opencam.desktop

echo "[5/8] Installing icon..."
mkdir -p ~/.local/share/icons/hicolor/scalable/apps
cp opencam.svg ~/.local/share/icons/hicolor/scalable/apps/

echo "[6/8] Ensuring app launcher environment variables..."
# GLib/gtk-launch only searches XDG_DATA_DIRS for .desktop files.
# Omarchy sets XDG_DATA_DIRS=/usr/local/share:/usr/share, which excludes ~/.local/share.
# Without this, the app menu cannot launch user-installed apps like opencam.
if ! grep -q 'XDG_DATA_DIRS.*\$HOME\/.local/share' ~/.bashrc 2>/dev/null; then
  {
    echo ''
    echo '# Opencam: allow app launcher to find user-installed .desktop files'
    echo 'export XDG_DATA_DIRS="$HOME/.local/share:$XDG_DATA_DIRS"'
  } >> ~/.bashrc
  echo "   Added XDG_DATA_DIRS to ~/.bashrc — please log out and back in (or restart Hyprland)."
else
  echo "   XDG_DATA_DIRS already configured in ~/.bashrc."
fi

# Aravis (GigE) library and typelib paths — needed for GigE camera support.
# When aravis is built from AUR but installed to user prefix, these vars help
# Python GI bindings find the library and typelib.
if ! grep -q 'Opencam: Aravis library path' ~/.bashrc 2>/dev/null; then
  {
    echo ''
    echo '# Opencam: Aravis (GigE) library and typelib paths'
    echo 'export LD_LIBRARY_PATH="$HOME/.local/lib:${LD_LIBRARY_PATH:-}"'
    echo 'export GI_TYPELIB_PATH="$HOME/.local/share/gir-1.0:${GI_TYPELIB_PATH:-}"'
  } >> ~/.bashrc
  echo "   Added LD_LIBRARY_PATH and GI_TYPELIB_PATH to ~/.bashrc."
else
  echo "   Aravis library paths already configured in ~/.bashrc."
fi

echo "[7/8] Refreshing caches..."
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database ~/.local/share/applications
fi
if [ -d ~/.local/share/icons/hicolor ] && command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t ~/.local/share/icons/hicolor || true
fi

echo "[8/8] Final self-check..."
if python_import_check "$PYTHON_PATH"; then
  echo "Installed. Search 'opencam' in your app launcher."
  echo "   (Log out and back in after first install for the app menu to pick it up.)"
  echo ""
  echo "=== GigE camera support (GenICam via Aravis) ==="
  echo "   System dependency (AUR package — needs sudo):"
  echo "     yay -S --needed aravis gobject-introspection"
  echo "   IMPORTANT: yay will build aravis, then need sudo to install it."
  echo "   Enter your sudo password when prompted. Without this final install step,"
  echo "   Python's GI bindings cannot find the Aravis library."
  echo "   (aravis is not in the official Arch repos; it is in the AUR.)"
  echo "   Without aravis, GigE camera mode is unavailable; USB V4L2 cameras still work."
  echo "   Your STCMBS43POE (MAC d47c443012c7) is pre-configured in KNOWN_GIGE_CAMERAS."
else
  echo "ERROR: final self-check failed." >&2
  exit 1
fi
