from PIL import Image
import sys
import os

src = 'assets/icons/icon.png'
dst = 'assets/icons/app_icon.png'
size = (1024, 1024)

def trim_border(img, tol=20):
    w, h = img.size
    # sample corner pixels to estimate background color
    corners = [img.getpixel((0, 0)), img.getpixel((w - 1, 0)), img.getpixel((0, h - 1)), img.getpixel((w - 1, h - 1))]
    # use RGB components
    avg = [sum(c[i] for c in corners) // 4 for i in range(3)]
    bg_r, bg_g, bg_b = avg

    # build mask of pixels that differ from bg color by tol
    pix = img.convert('RGBA').load()
    mask = Image.new('L', img.size, 0)
    mpx = mask.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = pix[x, y]
            if abs(r - bg_r) > tol or abs(g - bg_g) > tol or abs(b - bg_b) > tol:
                mpx[x, y] = 255

    bbox = mask.getbbox()
    if bbox:
        return img.crop(bbox)
    return img

def make_app_icon():
    if not os.path.exists(src):
        print('Source not found:', src)
        return

    im = Image.open(src).convert('RGBA')

    # Trim uniform border (like a white frame) if present
    trimmed = trim_border(im, tol=18)

    # Now scale to cover 1024x1024 and center-crop
    w, h = trimmed.size
    scale = max(size[0] / w, size[1] / h)
    new_w = int(w * scale)
    new_h = int(h * scale)
    resized = trimmed.resize((new_w, new_h), Image.LANCZOS)
    left = max(0, (new_w - size[0]) // 2)
    upper = max(0, (new_h - size[1]) // 2)
    right = left + size[0]
    lower = upper + size[1]
    cropped = resized.crop((left, upper, right, lower))

    # Preserve transparency: paste onto a transparent background and save
    background = Image.new('RGBA', size, (255, 255, 255, 0))
    background.paste(cropped, (0, 0), cropped)
    background.save(dst)
    print('Saved', dst)

if __name__ == '__main__':
    make_app_icon()
