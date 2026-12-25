//
//  StoredBackgroundStyle.swift
//  Studio
//
//  How a background and a border are written in a recording's edits.
//

import SwiftUI

struct StoredScreenshotBorder: Codable, Equatable {
    var style: AnnotationScreenshotBorderSettings.Style?
    var tint: AnnotationScreenshotBorderSettings.Tint?
    var blur: Double?
    var isEnabled: Bool
    var color: CodableSwatch
    var thickness: Double
    var opacity: Double

    init(_ settings: AnnotationScreenshotBorderSettings) {
        style = settings.style
        tint = settings.tint
        blur = Double(settings.blur)
        isEnabled = settings.isEnabled
        color = CodableSwatch(swatch: settings.color)
        thickness = Double(settings.thickness)
        opacity = Double(settings.opacity)
    }

    var settings: AnnotationScreenshotBorderSettings {
        AnnotationScreenshotBorderSettings(
            style: style ?? .solid,
            tint: tint ?? .dark,
            blur: CGFloat(min(max(blur ?? 0.45, 0), 1)),
            isEnabled: isEnabled,
            color: color.annotationSwatch,
            thickness: CGFloat(thickness),
            opacity: CGFloat(opacity)
        )
    }
}

enum StoredBackgroundStyle: Codable, Equatable {
    case none
    case solid(StoredColor)
    case gradient(StoredGradient)
    case customWallpaper(path: String)
}

struct StoredColor: Codable, Equatable {
    var id: String
    var title: String
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(_ color: AnnotationBackgroundColor) {
        id = color.id
        title = color.title
        red = Double(color.red)
        green = Double(color.green)
        blue = Double(color.blue)
        alpha = Double(color.alpha)
    }

    var backgroundColor: AnnotationBackgroundColor {
        AnnotationBackgroundColor(
            id,
            title: title,
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}

struct StoredGradient: Codable, Equatable {
    var id: String
    var title: String
    var colors: [StoredColor]
    var startX: Double
    var startY: Double
    var endX: Double
    var endY: Double

    init(_ gradient: AnnotationBackgroundGradient) {
        id = gradient.id
        title = gradient.title
        colors = gradient.colors.map(StoredColor.init)
        startX = Double(gradient.startPoint.x)
        startY = Double(gradient.startPoint.y)
        endX = Double(gradient.endPoint.x)
        endY = Double(gradient.endPoint.y)
    }

    var backgroundGradient: AnnotationBackgroundGradient {
        AnnotationBackgroundGradient(
            id: id,
            title: title,
            colors: colors.map(\.backgroundColor),
            startPoint: UnitPoint(x: CGFloat(startX), y: CGFloat(startY)),
            endPoint: UnitPoint(x: CGFloat(endX), y: CGFloat(endY))
        )
    }
}

struct CodableSwatch: Codable, Equatable {
    var id: String
    var title: String
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(swatch: AnnotationSwatch) {
        id = swatch.id
        title = swatch.title
        red = Double(swatch.red)
        green = Double(swatch.green)
        blue = Double(swatch.blue)
        alpha = Double(swatch.alpha)
    }

    var annotationSwatch: AnnotationSwatch {
        AnnotationSwatch(
            id,
            title: title,
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}
