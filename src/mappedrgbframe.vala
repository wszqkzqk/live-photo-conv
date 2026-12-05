/* Copyright 2024-2026 Zhou Qiankang <wszqkzqk@qq.com>
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with this library; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA  02110-1301  USA
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
*/

/**
 * A read-only mapped 8-bit RGB or RGBA video frame.
 *
 * Top-down frames are exposed in place with zero copies and stay mapped
 * until this object is destroyed. Bottom-up frames (negative stride) are
 * repacked into owned, tightly packed storage so consumers always see a
 * positive row stride.
 */
internal class LivePhotoConv.MappedRgbFrame : Object {
    public int width { get; private set; }
    public int height { get; private set; }
    public int stride { get; private set; }
    public int channels { get; private set; }
    public int row_bytes { get; private set; }
    public bool has_alpha { get; private set; }

    // Backed by either the mapped sample or packed_pixels.
    private unowned uint8[] data;
    private Gst.Sample? sample = null;
    private Gst.Video.Frame video_frame;
    private bool is_mapped = false;
    private uint8[]? packed_pixels = null;

    /**
     * Maps an RGB or RGBA sample for read-only pixel access.
     *
     * @param sample The Gst.Sample to map.
     * @throws Error if the sample is not RGB/RGBA, has invalid dimensions,
     * or its buffer cannot be mapped.
     */
    public MappedRgbFrame (Gst.Sample sample) throws Error {
        var info = new Gst.Video.Info ();
        if (!info.from_caps (sample.get_caps ())
            || info.finfo == null
            || (info.finfo.format != Gst.Video.Format.RGB
                && info.finfo.format != Gst.Video.Format.RGBA)) {
            throw new ExportError.GST_ERROR ("Expected an RGB or RGBA video sample");
        }
        if (info.width <= 0 || info.height <= 0) {
            throw new ExportError.GST_ERROR ("Invalid video frame dimensions");
        }

        this.width = info.width;
        this.height = info.height;
        this.has_alpha = info.finfo.format == Gst.Video.Format.RGBA;
        this.channels = this.has_alpha ? 4 : 3;
        this.row_bytes = this.width * this.channels;
        if (this.height > int.MAX / this.row_bytes) {
            throw new ExportError.GST_ERROR ("Video frame is too large to address");
        }

        this.video_frame = Gst.Video.Frame ();
        if (!this.video_frame.map (info, sample.get_buffer (), Gst.MapFlags.READ)) {
            throw new ExportError.GST_ERROR ("Cannot map the video frame buffer");
        }
        this.is_mapped = true;

        // GstVideoFrame embeds GstVideoInfo inline; the VAPI incorrectly exposes it as a reference.
        int raw_stride = ((Gst.Video.Info*) &this.video_frame.info)->stride[0];
        // Single-row frames may report stride 0.
        int stride = raw_stride != 0 ? raw_stride : this.row_bytes;
        int64 abs_stride = stride < 0 ? -(int64) stride : (int64) stride;
        if (abs_stride < this.row_bytes) {
            unmap_frame ();
            throw new ExportError.GST_ERROR ("Video frame stride is smaller than its pixel data");
        }

        if (stride > 0 && (int64) stride * (this.height - 1) + this.row_bytes <= int.MAX) {
            this.sample = sample;
            this.stride = stride;
            unowned uint8[] view = (uint8[]) this.video_frame.data[0];
            view.length = stride * (this.height - 1) + this.row_bytes;
            this.data = view;
        } else {
            uint8* plane = (uint8*) this.video_frame.data[0];
            this.packed_pixels = new uint8[this.row_bytes * this.height];
            for (int y = 0; y < this.height; y++) {
                Memory.copy (&this.packed_pixels[y * this.row_bytes], plane + (int64) y * stride, this.row_bytes);
            }
            unmap_frame ();
            this.stride = this.row_bytes;
            this.data = this.packed_pixels;
        }
    }

    ~MappedRgbFrame () {
        unmap_frame ();
    }

    private void unmap_frame () {
        if (this.is_mapped) {
            this.video_frame.unmap ();
            this.is_mapped = false;
        }
    }

    /**
     * Returns a zero-copy view of one row's active pixels.
     *
     * @param y Row index, starting at 0 for the top row.
     * @return An unowned slice of `row_bytes` bytes, valid while this frame is alive.
     */
    public unowned uint8[] row (int y) {
        int start = y * this.stride;
        return this.data[start : start + this.row_bytes];
    }

    /**
     * Wraps the frame's pixels in a Gdk.Pixbuf without copying.
     *
     * The returned pixbuf holds a reference to this frame, keeping the
     * pixel storage valid for the pixbuf's own lifetime.
     */
    public Gdk.Pixbuf to_pixbuf () {
        var pixbuf = new Gdk.Pixbuf.with_unowned_data (
            this.data,
            Gdk.Colorspace.RGB,
            this.has_alpha,
            8,
            this.width,
            this.height,
            this.stride
        );
        pixbuf.set_data<MappedRgbFrame> ("mapped-rgb-frame", this);
        return pixbuf;
    }
}
