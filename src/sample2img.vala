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

namespace LivePhotoConv {

    // gdk-pixbuf's Android saver hands pixels to AndroidBitmap_compress()
    // as RGBA_8888; other platforms' savers accept RGB directly.
#if ANDROID
    internal const string GST_RAW_VIDEO_CAPS = "video/x-raw,format=RGBA,depth=8";
#else
    internal const string GST_RAW_VIDEO_CAPS = "video/x-raw,format=RGB,depth=8";
#endif

    /**
     * Returns the pixbuf with an opaque alpha channel, adding one if missing.
     *
     * gdk-pixbuf's Android saver rejects pixbufs without alpha; on other
     * platforms the pixbuf is returned unchanged.
     *
     * @param pixbuf The pixbuf to convert.
     * @return The pixbuf with an alpha channel, or the input itself if it already has one.
     */
    internal Gdk.Pixbuf pixbuf_with_opaque_alpha (Gdk.Pixbuf pixbuf) {
#if ANDROID
        return pixbuf.has_alpha ? pixbuf : pixbuf.add_alpha (false, 0, 0, 0);
#else
        return pixbuf;
#endif
    }
}

/**
 * Represents a class for converting a GStreamer sample to an image file.
*/
internal class LivePhotoConv.Sample2Img : Object {

    // GExiv2 handles are not thread-safe
    private static Mutex export_mutex;

    private Gst.Sample sample;

    public string output_format {get; set;}
    public string filename {get; set;}

    /**
     * Constructor for the Sample2Img class.
     *
     * @param sample The Gst.Sample object to be processed.
     * @param filename The name of the output file.
     * @param output_format The format of the output file.
    */
    public Sample2Img (Gst.Sample sample, string filename, string output_format) {
        this.sample = sample;
        this.filename = filename;
        this.output_format = output_format;
    }

    /**
     * Export the sample as an image.
     *
     * @param metadata The metadata to be saved along with the image. (optional)
     * @throws Error if an error occurs during the export process.
    */
    public void export (GExiv2.Metadata? metadata = null) throws Error {
        var frame = new MappedRgbFrame (this.sample);
        var pixbuf = pixbuf_with_opaque_alpha (frame.to_pixbuf ());
        pixbuf.save (filename, output_format);

        Reporter.info_puts ("Exported image", filename);

        if (metadata != null) {
            export_mutex.lock ();
            try {
                metadata.save_file (filename);
            } catch (Error e) {
                throw new ExportError.METADATA_EXPORT_ERROR ("Cannot save metadata to `%s': %s", filename, e.message);
            } finally {
                export_mutex.unlock ();
            }
        }
    }

    public void save_to_stream (OutputStream stream) throws Error {
        var frame = new MappedRgbFrame (this.sample);
        var pixbuf = pixbuf_with_opaque_alpha (frame.to_pixbuf ());
        pixbuf.save_to_stream (stream, output_format);
    }
}
