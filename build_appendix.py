import os
import glob
import re

OUTPUT_MD = "Project_Code_Appendix.md"

pi_code = ["tools/pi_main.py"]

firebase_files = [
    "lib/services/firebase_service.dart",
    "lib/services/notification_service.dart",
    "lib/services/messaging_service.dart",
    "lib/services/alert_service.dart",
]

# We should also list the screens dir
screen_files = sorted(glob.glob("lib/screens/*.dart", recursive=True))

def clean_python(code):
    lines = code.split('\n')
    cleaned = []
    for line in lines:
        stripped = line.strip()
        # skip comment-only lines unless they are headings
        if stripped.startswith('#') and not stripped.startswith('# ='):
            continue
        # handle inline comments
        if ' #' in line:
            # We assume no '#' inside strings. It's a risk but usually fine for simple cases
            line = line.split(' #')[0].rstrip()
            
        cleaned.append(line)
        
    # Remove multiple blank lines
    res = "\n".join(cleaned)
    res = re.sub(r'\n{3,}', '\n\n', res)
    return res

def clean_dart(code):
    lines = code.split('\n')
    cleaned = []
    for line in lines:
        stripped = line.strip()
        # skip comment-only lines
        if stripped.startswith('//'):
            continue
        # handle inline comments
        if ' //' in line:
            line = line.split(' //')[0].rstrip()
            
        cleaned.append(line)
        
    res = "\n".join(cleaned)
    res = re.sub(r'/\*.*?\*/', '', res, flags=re.DOTALL)
    # Remove multiple blank lines
    res = re.sub(r'\n{3,}', '\n\n', res)
    return res

def append_to_md(f_md, title, lang, files):
    f_md.write(f"# {title}\n\n")
    for fpath in files:
        if not os.path.exists(fpath):
            continue
        with open(fpath, 'r', encoding='utf-8') as f:
            code = f.read()
        
        if lang == 'python':
            code = clean_python(code)
        elif lang == 'dart':
            code = clean_dart(code)
            
        filename = os.path.basename(fpath)
        f_md.write(f"## {filename}\n\n")
        f_md.write(f"```{lang}\n{code}\n```\n\n")

if __name__ == "__main__":
    with open(OUTPUT_MD, 'w', encoding='utf-8') as f_md:
        
        append_to_md(f_md, "Raspberry Pi Code", "python", pi_code)
        append_to_md(f_md, "Firebase Code", "dart", firebase_files)
        append_to_md(f_md, "App Screens Code", "dart", screen_files)

    print(f"Generated {OUTPUT_MD}")
