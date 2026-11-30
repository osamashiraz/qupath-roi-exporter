/**
 * export_multires_ROIs.groovy  (qupath-roi-exporter 0.1.3)
 *
 * For the CURRENTLY OPEN image in QuPath:
 *   1. Imports annotation polygons from a matching GeoJSON file
 *   2. Optionally replaces each annotation's shape with a new circular ROI
 *      of a fixed radius, centred on the original annotation's centroid
 *   3. Exports a crop for each (possibly re-shaped) annotation at every
 *      requested magnification-equivalent (default 10,20,40), optionally
 *      with the ROI boundary and a scale bar drawn into the pixels
 *   4. Writes <image>_manifest.csv next to the crops: one row per crop with
 *      its pixel size, field of view, position, drawing settings, output
 *      format and the QuPath and tool versions
 *
 * "Magnification" here means a pixel size: MPP(mag) = mppReferenceConstant / mag
 * (0.25 um/px at 40x by default). It is not an optical magnification, and
 * resolution is limited by the original scan. When the requested pixel size
 * is smaller than the scan's own pixel size, the crop is enlarged by
 * interpolation and holds no extra detail: the script warns, adds
 * "_upsampled" to the file name, and `-a allowUpsampling=false` skips those
 * crops instead.
 *
 * ---- ROI SHAPE (roiMode) ----
 *   'original' - use the annotation's own imported shape as-is
 *   'circle'   - ignore the original shape; build a new circle of radius
 *                `radiusMicrons` centred on the original centroid. Useful
 *                for standardising region size/shape across annotations.
 *                The circle is NOT the drawn region: it can include
 *                unannotated tissue. If the circle is wider than the crop
 *                (fixed_fov at high magnification) its outline is cut off;
 *                the script warns and the manifest says so.
 *
 * ---- CROP MODE (cropMode) ----
 *   'annotation' - crop = the (possibly re-shaped) ROI's own bounding box.
 *                  Changing magnification only changes pixel density of
 *                  that same area - it will NOT look "more zoomed in".
 *   'fixed_fov'  - crop = a fixed physical square (in microns) centred on
 *                  the ROI's centroid, sized per magnification as
 *                  fovReferenceConstant / mag. Higher magnifications show a
 *                  smaller area, which mimics the framing of a microscope
 *                  view; it does not add optical detail beyond the scan.
 *
 * Run headless via bin/run_export.sh, or in the QuPath GUI via
 * Automate > Script editor (with the target image open). Only the
 * annotations imported from the GeoJSON are exported; annotations already
 * in the image are left alone.
 */

import qupath.lib.io.GsonTools
import qupath.lib.objects.PathObject
import qupath.lib.objects.PathObjects
import qupath.lib.regions.RegionRequest
import qupath.lib.roi.ROIs
import com.google.gson.reflect.TypeToken
import com.google.gson.JsonParser
import java.awt.Color
import java.awt.BasicStroke
import java.awt.RenderingHints
import java.awt.geom.AffineTransform
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam
import javax.imageio.IIOImage
import javax.imageio.stream.FileImageOutputStream

def TOOL_VERSION = '0.1.3'

// ---------------- CLI ARGUMENT PARSING ----------------
// `QuPath script <this file> -i <image> -a key=value ...` puts one "key=value"
// string per -a flag into `args`. From the GUI script editor `args` is absent
// and all defaults below apply.
def cliArgs = [:]
try {
    if (args != null) {
        args.each { a ->
            def parts = a.toString().split('=', 2)
            if (parts.length == 2) cliArgs[parts[0]] = parts[1]
        }
    }
} catch (MissingPropertyException e) {
    // `args` doesn't exist (GUI script editor) - use defaults
}
def getArg = { key, defaultVal -> cliArgs.containsKey(key) && cliArgs[key] != '' ? cliArgs[key] : defaultVal }

// Stop with a clear message (and a non-zero exit code when run headless)
def fail = { String msg -> throw new IllegalArgumentException("qupath-roi-exporter: " + msg) }
def checkChoice = { String name, value, List allowed ->
    if (!(value in allowed)) fail("${name} must be one of ${allowed.join(', ')} (got '${value}')")
    value
}
def parseBool = { String name, value ->
    def v = value.toString().toLowerCase()
    if (!(v in ['true', 'false'])) fail("${name} must be true or false (got '${value}')")
    v == 'true'
}
def parseNumber = { String name, value ->
    Double v
    try { v = value as Double } catch (Exception e) { fail("${name} must be a number (got '${value}')") }
    if (v.isNaN() || v.isInfinite()) fail("${name} must be a finite number (got '${value}')")
    v
}
def parsePositive = { String name, value ->
    def v = parseNumber(name, value)
    if (!(v > 0)) fail("${name} must be greater than 0 (got '${value}')")
    v
}

// ---------------- USER SETTINGS ----------------
// Edit here, or override from the command line with `-a key=value`.
def geojsonPath = getArg('geojson', "/path/to/annotations/annotations.geojson")
def outputDir   = getArg('output', "/path/to/output_folder")

// ---- ROI shape ----
def roiMode = checkChoice('roiMode', getArg('roiMode', 'circle'), ['original', 'circle'])
def radiusMicrons = parsePositive('radiusMicrons', getArg('radiusMicrons', '250.0'))
def addCircleToHierarchy = parseBool('addCircleToHierarchy', getArg('addCircleToHierarchy', 'false'))

// ---- Crop mode ----
def cropMode = checkChoice('cropMode', getArg('cropMode', 'fixed_fov'), ['annotation', 'fixed_fov'])

// Which magnifications to export, e.g. "-a magnifications=10,40".
// MPP and FOV come from the formulas below, so any positive value works.
def requestedMags = getArg('magnifications', '10,20,40').split(',')
    .collect { it.trim() }.findAll { it }
    .collect { m ->
        def v = parseNumber('magnifications', m)
        if (v <= 0) fail("magnifications must be > 0 (got '${m}')")
        // keep "40" rather than "40.0" in file names
        (v == Math.rint(v)) ? (v as Integer) : v
    }.unique()
if (requestedMags.isEmpty()) fail("magnifications is empty")

// MPP(mag) = mppReferenceConstant / mag   -> 0.25 um/px at 40x by default
// FOV(mag) = fovReferenceConstant / mag   -> 500 um field of view at 40x by default
def mppReferenceConstant = parsePositive('mppReferenceConstant', getArg('mppReferenceConstant', '10.0'))
def fovReferenceConstant = parsePositive('fovReferenceConstant', getArg('fovReferenceConstant', '20000.0'))
def allowUpsampling = parseBool('allowUpsampling', getArg('allowUpsampling', 'true'))

def targetMPP  = requestedMags.collectEntries { mag -> [mag, mppReferenceConstant / mag] }
def fovMicrons = requestedMags.collectEntries { mag -> [mag, fovReferenceConstant / mag] }

// ---- Output format and quality ----
def imageFormat = checkChoice('format', getArg('format', 'png').toLowerCase(), ['png', 'tif', 'jpg'])
def jpegQuality = parseNumber('jpegQuality', getArg('jpegQuality', '0.95'))          // 0.0-1.0, jpg only
if (jpegQuality < 0 || jpegQuality > 1) fail("jpegQuality must be between 0 and 1 (got ${jpegQuality})")
def tiffCompression = checkChoice('tiffCompression', getArg('tiffCompression', 'LZW'), ['LZW', 'Deflate', 'NONE'])
def pngLevelArg = getArg('pngCompressionLevel', '6').toString()
if (!(pngLevelArg ==~ /[0-9]/)) fail("pngCompressionLevel must be a whole number 0-9 (got '${pngLevelArg}')")
def pngCompressionLevel = pngLevelArg as Integer   // 0-9, lossless

// ---- Boundary overlay ----
def drawBoundary    = parseBool('drawBoundary', getArg('drawBoundary', 'true'))
def boundaryColorHex = getArg('boundaryColor', '#FFFF00')   // yellow
def boundaryColor
try { boundaryColor = Color.decode(boundaryColorHex.startsWith('#') ? boundaryColorHex : '#' + boundaryColorHex) }
catch (Exception e) { fail("boundaryColor must be a hex colour such as #FFFF00 (got '${boundaryColorHex}')") }
def boundaryWidthPx = parsePositive('boundaryWidthPx', getArg('boundaryWidthPx', '3.0'))

// ---- Scale bar ----
// Font size, margin and thickness default to a fraction of the crop width,
// so the bar looks the same on a 500 px crop and a 4000 px crop. Pass a pixel
// value (e.g. -a scaleBarFontSize=24) to fix it instead.
def addScaleBar         = parseBool('addScaleBar', getArg('addScaleBar', 'true'))
def scaleBarPosition    = checkChoice('scaleBarPosition', getArg('scaleBarPosition', 'bottom-right'), ['bottom-left', 'bottom-right'])
def scaleBarColor       = new Color(255, 255, 255)   // white bar + label, with a black outline
def scaleBarMaxFraction = parsePositive('scaleBarMaxFraction', getArg('scaleBarMaxFraction', '0.25'))  // bar length cap, fraction of width
if (scaleBarMaxFraction > 1) fail("scaleBarMaxFraction must be at most 1 (got ${scaleBarMaxFraction})")
def scaleBarMarginArg    = getArg('scaleBarMarginPx', null)
def scaleBarThicknessArg = getArg('scaleBarThicknessPx', null)
def scaleBarFontSizeArg  = getArg('scaleBarFontSize', null)
def scaleBarMarginPx    = scaleBarMarginArg    != null ? parsePositive('scaleBarMarginPx', scaleBarMarginArg) : null
def scaleBarThicknessPx = scaleBarThicknessArg != null ? parsePositive('scaleBarThicknessPx', scaleBarThicknessArg) : null
def scaleBarFontSize    = scaleBarFontSizeArg  != null ? parsePositive('scaleBarFontSize', scaleBarFontSizeArg) : null
// -------------------------------------------------

def imageData = getCurrentImageData()
if (imageData == null) fail("no image is open (headless: pass the image with -i)")
def server = imageData.getServer()
def hierarchy = imageData.getHierarchy()
def qupathVersion = 'unknown'
try { qupathVersion = qupath.lib.common.GeneralTools.getVersion() ?: 'unknown' } catch (Throwable e) { }
def sourceImageName = server.getMetadata().getName()

// 1. Import GeoJSON annotations into the current image
def gsonFile = new File(geojsonPath)
if (!gsonFile.exists()) fail("GeoJSON not found at ${geojsonPath}")
def gson = GsonTools.getInstance()
def type = new TypeToken<List<PathObject>>() {}.getType()

// GeoJSON can be a bare array of features or a FeatureCollection - handle both.
def parsedJson = JsonParser.parseString(gsonFile.text)
def featureElement = (parsedJson.isJsonObject() && parsedJson.getAsJsonObject().has("features")) ?
    parsedJson.getAsJsonObject().get("features") : parsedJson

List<PathObject> annotations = gson.fromJson(featureElement, type)
// Keep annotations only (a GeoJSON exported from QuPath may also hold detections/cells)
annotations = annotations.findAll { it != null && it.isAnnotation() && it.getROI() != null }
if (annotations.isEmpty()) fail("no annotations with a shape found in ${geojsonPath}")
hierarchy.addObjects(annotations)
fireHierarchyUpdate()
println "Imported ${annotations.size()} annotations from ${geojsonPath}"

// 2. Prepare output directory
mkdirs(outputDir)

// 3. Clean image name for file naming
def imageName = getProjectEntry() != null ? getProjectEntry().getImageName() : server.getMetadata().getName()
imageName = imageName.replaceAll("(?i)\\.ome\\.tiff?\$", "").replaceAll("(?i)\\.(tiff?|svs|ndpi|scn|mrxs)\$", "")
                     .replaceAll("[^a-zA-Z0-9_-]", "_")

// 4. Native pixel size (um/px at downsample = 1)
def currentMPP = server.getPixelCalibration().getAveragedPixelSizeMicrons()
if (currentMPP == null || currentMPP.isNaN()) {
    fail("this image has no pixel size (MPP) metadata, so magnifications cannot be computed. " +
         "Set the pixel size in QuPath (Image tab > double-click pixel size) and re-save the image.")
}
def nativeMag = mppReferenceConstant / currentMPP
def pc = server.getPixelCalibration()
println "Native pixel size: ${currentMPP} um/px (close to ${String.format('%.0f', nativeMag)}x on this tool's scale, " +
        "where ${mppReferenceConstant / 40} um/px is called 40x)"
if (pc.getPixelWidthMicrons() > 0 && pc.getPixelHeightMicrons() > 0 &&
        Math.abs(pc.getPixelWidthMicrons() - pc.getPixelHeightMicrons()) / currentMPP > 0.01) {
    println "WARNING: pixels are not square (${pc.getPixelWidthMicrons()} x ${pc.getPixelHeightMicrons()} um); " +
            "this tool uses their average, so scale bars are off by up to " +
            "${String.format('%.1f', 100 * Math.abs(pc.getPixelWidthMicrons() - pc.getPixelHeightMicrons()) / (2 * currentMPP))}% in one direction."
}
println "ROI mode: ${roiMode}   Crop mode: ${cropMode}"

// Magnifications finer than the scan are interpolated, not real detail
def upsampledMags = requestedMags.findAll { mag -> targetMPP[mag] < currentMPP - 1e-9 }
if (!upsampledMags.isEmpty()) {
    if (allowUpsampling) {
        println "WARNING: ${upsampledMags.collect { it + 'x' }.join(', ')} ask for smaller pixels than the scan has " +
                "(${currentMPP} um/px). Those crops are enlarged by interpolation and hold no extra detail; " +
                "their file names end in _upsampled. Pass allowUpsampling=false to skip them."
    } else {
        println "Skipping ${upsampledMags.collect { it + 'x' }.join(', ')}: finer than the scan's pixel size (allowUpsampling=false)."
        requestedMags = requestedMags - upsampledMags
        if (requestedMags.isEmpty()) fail("every requested magnification is finer than the scan; nothing to export")
    }
}

// Helper: a circle of radiusUm centred on an existing ROI's centroid
def buildCircleROI = { origRoi, radiusUm, mpp ->
    double cx = origRoi.getCentroidX()
    double cy = origRoi.getCentroidY()
    double rPx = radiusUm / mpp
    return ROIs.createEllipseROI(cx - rPx, cy - rPx, rPx * 2, rPx * 2, origRoi.getImagePlane())
}

// Helper: write a BufferedImage with explicit quality/compression settings
def writeImageWithQuality = { img, path, format ->
    def writers = ImageIO.getImageWritersByFormatName(format)
    if (!writers.hasNext()) {
        if (!ImageIO.write(img, format, new File(path))) throw new IOException("no image writer for '${format}'")
        return
    }
    def writer = writers.next()
    def param = writer.getDefaultWriteParam()

    if (format == "jpg") {
        param.setCompressionMode(ImageWriteParam.MODE_EXPLICIT)
        param.setCompressionQuality((float) jpegQuality)
    } else if (format == "tif") {
        if (param.canWriteCompressed()) {
            if (tiffCompression == "NONE") {
                param.setCompressionMode(ImageWriteParam.MODE_DISABLED)
            } else {
                param.setCompressionMode(ImageWriteParam.MODE_EXPLICIT)
                param.setCompressionType(tiffCompression)
            }
        }
    } else if (format == "png") {
        if (param.canWriteCompressed()) {
            param.setCompressionMode(ImageWriteParam.MODE_EXPLICIT)
            param.setCompressionQuality((float) (1.0f - (pngCompressionLevel / 9.0f)))  // PNG writer: quality is inverse of level
        }
    }

    def file = new File(path)
    if (file.exists()) file.delete()   // FileImageOutputStream does not truncate an existing file
    def ios = new FileImageOutputStream(file)
    try {
        writer.setOutput(ios)
        writer.write(null, new IIOImage(img, null, null), param)
    } finally {
        writer.dispose()
        ios.close()
    }
}

// Helper: draw a scale bar with an auto-chosen round length; returns its length in um
def drawScaleBar = { g2d, imgWidthPx, imgHeightPx, outputMPP ->
    def niceLengthsUm = [10000, 5000, 2000, 1000, 500, 250, 200, 150, 100, 75, 50, 25, 20, 10, 5, 2, 1]

    double ref = Math.min(imgWidthPx, imgHeightPx)
    double margin   = scaleBarMarginPx    != null ? scaleBarMarginPx    : Math.max(4d, ref * 0.045)
    double barH     = scaleBarThicknessPx != null ? scaleBarThicknessPx : Math.max(2d, ref * 0.005)
    double fontSize = scaleBarFontSize    != null ? scaleBarFontSize    : Math.max(10d, ref * 0.045)

    double maxBarUm = imgWidthPx * scaleBarMaxFraction * outputMPP
    def nice = niceLengthsUm.find { it <= maxBarUm }
    if (nice == null) return null   // crop too small for a 1 um bar: draw none (noted in the manifest)
    double barLengthUm = nice
    double barLengthPx = barLengthUm / outputMPP

    double x0 = (scaleBarPosition == 'bottom-left') ? margin : (imgWidthPx - margin - barLengthPx)
    double y0 = imgHeightPx - margin - barH

    // White bar with a thin black outline so it reads on light and dark tissue
    g2d.setColor(Color.BLACK)
    g2d.fillRect((int) x0 - 1, (int) y0 - 1, (int) Math.round(barLengthPx) + 2, (int) Math.round(barH) + 2)
    g2d.setColor(scaleBarColor)
    g2d.fillRect((int) x0, (int) y0, (int) Math.round(barLengthPx), (int) Math.round(barH))

    g2d.setFont(g2d.getFont().deriveFont((float) fontSize))
    def micro = g2d.getFont().canDisplay('µ' as char) ? 'µm' : 'um'
    def label = (barLengthUm >= 1000) ?
        (barLengthUm % 1000 == 0 ? "${(int) (barLengthUm / 1000)} mm" : "${barLengthUm / 1000} mm") :
        "${(int) barLengthUm} ${micro}"
    def fm = g2d.getFontMetrics()
    double textX = x0 + (barLengthPx - fm.stringWidth(label)) / 2
    double textY = y0 - Math.max(4d, fontSize * 0.25)
    double shadow = Math.max(1d, fontSize / 24)

    g2d.setColor(Color.BLACK)
    g2d.drawString(label, (float) (textX + shadow), (float) (textY + shadow))
    g2d.setColor(scaleBarColor)
    g2d.drawString(label, (float) textX, (float) textY)
    return barLengthUm
}

// 5. Export each imported annotation at each requested magnification
println "Exporting ${annotations.size()} annotations at: ${requestedMags.collect { it + 'x' }.join(', ')}"
def formatSetting = imageFormat == 'jpg' ? "jpeg_quality=${jpegQuality}" :
                    imageFormat == 'tif' ? "tiff_compression=${tiffCompression}" : "png_level=${pngCompressionLevel} (lossless)"

def manifestRows = []
def nFailed = 0
def nClipped = 0
def usedLabels = [] as Set

annotations.eachWithIndex { annotation, idx ->
    def originalRoi = annotation.getROI()

    // Everything downstream (crop + boundary) uses exportRoi
    def exportRoi = originalRoi
    if (roiMode == 'circle') {
        exportRoi = buildCircleROI(originalRoi, radiusMicrons, currentMPP)
        if (addCircleToHierarchy) {
            hierarchy.addObject(PathObjects.createAnnotationObject(exportRoi, annotation.getPathClass()))
        }
    }

    def annotationName = annotation.getName()
    def label = annotationName != null ? annotationName :
        ((annotation.getPathClass() != null ? annotation.getPathClass().toString() : "annotation") + "_${idx}")
    label = label.replaceAll("[^a-zA-Z0-9_-]", "_")
    // Two annotations with the same name would overwrite each other's files
    if (usedLabels.contains(label)) {
        def base = label
        int k = idx
        while (usedLabels.contains("${base}_${k}".toString())) k++
        label = "${base}_${k}".toString()
    }
    usedLabels << label

    requestedMags.each { mag ->
        double downsample = targetMPP[mag] / currentMPP
        RegionRequest request
        def note = ''

        if (cropMode == 'fixed_fov') {
            double fovPx = fovMicrons[mag] / currentMPP
            double w = Math.min(fovPx, server.getWidth())
            double h = Math.min(fovPx, server.getHeight())
            if (w < fovPx || h < fovPx) note = 'field of view larger than image; cropped to image'
            double x = exportRoi.getCentroidX() - w / 2
            double y = exportRoi.getCentroidY() - h / 2
            // Keep the crop inside the image; near an edge the ROI is no longer centred
            double xc = Math.max(0, Math.min(x, server.getWidth() - w))
            double yc = Math.max(0, Math.min(y, server.getHeight() - h))
            if (note == '' && (Math.abs(xc - x) > 0.5 || Math.abs(yc - y) > 0.5)) note = 'near image edge; ROI not centred'
            request = RegionRequest.createInstance(
                server.getPath(), downsample,
                (int) Math.round(xc), (int) Math.round(yc),
                (int) Math.round(w), (int) Math.round(h),
                exportRoi.getZ(), exportRoi.getT()
            )
        } else {
            // Pad the ROI's box by half the outline width (in scan pixels) so the drawn line is not cut off
            double pad = drawBoundary ? Math.ceil(boundaryWidthPx / 2.0 * downsample) + 1 : 0
            double x0 = Math.max(0, Math.floor(exportRoi.getBoundsX() - pad))
            double y0 = Math.max(0, Math.floor(exportRoi.getBoundsY() - pad))
            double x1 = Math.min(server.getWidth(), Math.ceil(exportRoi.getBoundsX() + exportRoi.getBoundsWidth() + pad))
            double y1 = Math.min(server.getHeight(), Math.ceil(exportRoi.getBoundsY() + exportRoi.getBoundsHeight() + pad))
            request = RegionRequest.createInstance(server.getPath(), downsample,
                (int) x0, (int) y0, (int) (x1 - x0), (int) (y1 - y0), exportRoi.getZ(), exportRoi.getT())
        }

        def upsampled = downsample < 1 - 1e-9
        def fileName = "${imageName}_${label}_${mag}x${upsampled ? '_upsampled' : ''}.${imageFormat}"
        def outputPath = buildFilePath(outputDir, fileName)

        // Is the whole ROI outline (including half the drawn line width) inside the crop?
        double halfLine = drawBoundary ? boundaryWidthPx / 2.0 * downsample : 0
        def outlineInCrop = exportRoi.getBoundsX() - halfLine >= request.getX() - 0.5 &&
                exportRoi.getBoundsY() - halfLine >= request.getY() - 0.5 &&
                exportRoi.getBoundsX() + exportRoi.getBoundsWidth() + halfLine <= request.getX() + request.getWidth() + 0.5 &&
                exportRoi.getBoundsY() + exportRoi.getBoundsHeight() + halfLine <= request.getY() + request.getHeight() + 0.5
        if (!outlineInCrop) {
            note = (note ? note + '; ' : '') + 'ROI outline cut off by the crop edge'
            nClipped++
        }

        try {
            def img = server.readRegion(request)
            Double barUm = null

            if (drawBoundary || addScaleBar) {
                def g2d = img.createGraphics()
                g2d.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON)
                g2d.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING, RenderingHints.VALUE_TEXT_ANTIALIAS_ON)

                if (drawBoundary) {
                    g2d.setColor(boundaryColor)
                    g2d.setStroke(new BasicStroke((float) boundaryWidthPx))
                    def transform = new AffineTransform()
                    transform.scale(1.0 / request.getDownsample(), 1.0 / request.getDownsample())
                    transform.translate(-request.getX(), -request.getY())
                    g2d.draw(transform.createTransformedShape(exportRoi.getShape()))
                }

                if (addScaleBar) {
                    barUm = drawScaleBar(g2d, img.getWidth(), img.getHeight(), currentMPP * request.getDownsample())
                    if (barUm == null) note = (note ? note + '; ' : '') + 'crop too small for a scale bar; none drawn'
                }
                g2d.dispose()
            }

            writeImageWithQuality(img, outputPath, imageFormat)
            println "  wrote ${fileName}  (downsample=${downsample.round(3)}, " +
                    "FOV=${cropMode == 'fixed_fov' ? fovMicrons[mag] + 'um' : 'ROI bbox'}, roi=${roiMode}" +
                    "${upsampled ? ', UPSAMPLED' : ''}${note ? ', ' + note : ''})"

            manifestRows << [
                fileName, label, mag,
                String.format('%.5f', currentMPP * request.getDownsample()),
                String.format('%.5f', currentMPP),
                String.format('%.4f', request.getDownsample()),
                upsampled,
                cropMode, roiMode,
                roiMode == 'circle' ? radiusMicrons : '',
                String.format('%.1f', request.getWidth() * currentMPP),
                String.format('%.1f', request.getHeight() * currentMPP),
                request.getX(), request.getY(), request.getWidth(), request.getHeight(),
                img.getWidth(), img.getHeight(),
                String.format('%.1f', exportRoi.getCentroidX()), String.format('%.1f', exportRoi.getCentroidY()),
                barUm != null ? (barUm == Math.rint(barUm) ? String.valueOf((long) barUm) : String.valueOf(barUm)) : '',
                outlineInCrop,
                drawBoundary, drawBoundary ? String.format('#%06X', boundaryColor.getRGB() & 0xFFFFFF) : '',
                drawBoundary ? boundaryWidthPx : '',
                addScaleBar ? scaleBarPosition : '',
                imageFormat, formatSetting,
                mppReferenceConstant, fovReferenceConstant,
                exportRoi.getZ(), exportRoi.getT(),
                sourceImageName, qupathVersion,
                note, TOOL_VERSION
            ]
        } catch (Exception e) {
            nFailed++
            println "  FAILED ${fileName}: ${e.getMessage()}"
        }
    }
}

if (roiMode == 'circle' && addCircleToHierarchy) {
    fireHierarchyUpdate()
}

// 6. Manifest: one row per crop, for figure legends and methods sections
def header = ['file', 'annotation', 'magnification', 'output_um_per_px', 'native_um_per_px', 'downsample',
              'upsampled', 'crop_mode', 'roi_mode', 'circle_radius_um', 'fov_width_um', 'fov_height_um',
              'region_x_px', 'region_y_px', 'region_width_px', 'region_height_px',
              'output_width_px', 'output_height_px', 'roi_centroid_x_px', 'roi_centroid_y_px',
              'scale_bar_um', 'roi_outline_in_crop', 'boundary_drawn', 'boundary_color', 'boundary_width_px',
              'scale_bar_position', 'format', 'format_setting', 'mpp_reference', 'fov_reference', 'z', 't',
              'source_image', 'qupath_version', 'note', 'tool_version']
def csvCell = { v ->
    def s = v == null ? '' : v.toString()
    (s.contains(',') || s.contains('"')) ? '"' + s.replace('"', '""') + '"' : s
}
def manifestFile = new File(buildFilePath(outputDir, "${imageName}_manifest.csv"))
manifestFile.text = ([header] + manifestRows).collect { row -> row.collect(csvCell).join(',') }.join('\n') + '\n'
println "Wrote ${manifestFile.getName()} (${manifestRows.size()} crops)"
if (nClipped > 0) {
    println "WARNING: in ${nClipped} crop(s) the ROI outline is cut off by the crop edge (roi_outline_in_crop = false). " +
            (roiMode == 'circle' ? "The circle is wider than the field of view: use a smaller --radius, or --roi-mode original." :
                                   "The annotation is larger than the field of view or near the image edge.")
}

if (nFailed > 0) {
    throw new RuntimeException("qupath-roi-exporter: ${nFailed} crop(s) failed; see the FAILED lines above")
}
println "Done."

/*
 * ---------------- BATCH PROCESSING NOTES ----------------
 *
 * Simplest: loop over images with bin/run_export.sh (see examples/batch_example.sh).
 *
 * Inside a QuPath project instead:
 * 1. Add all images to a project (File > Project > Add images).
 * 2. Build the GeoJSON path from the project entry, e.g.:
 *      def geojsonPath = "/path/to/annotations/" +
 *          getProjectEntry().getImageName().replaceAll("\\.ome\\.tiff?\$", "") + ".geojson"
 * 3. Automate > Script editor > paste this script > Run > "Run for project".
 *    Run it once per project: each run imports the GeoJSON again, so
 *    saving the project after a run would keep duplicate annotations.
 */
